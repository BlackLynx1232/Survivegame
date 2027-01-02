# frozen_string_literal: true

require 'digest'
require 'json'
require_relative 'platform'

# The trainer is started only when a world opens, never from a game tick.
module MobNavigation
  SCRIPT = File.expand_path('../rust_engine/native/train_navigation.py', __dir__)
  # Общий модуль обучения: его правка тоже меняет веса, поэтому он входит в
  # дайджест вместе со скриптом тренера.
  SHARED_SOURCE = File.expand_path('../rust_engine/native/mob_learning.py', __dir__)

  class Worker
    FEATURE_COUNT = 8
    MAX_MODEL_BYTES = 4096

    attr_reader :installed_digest

    def initialize(script: SCRIPT, cache_root: nil, model_sink: nil,
                   cache_name: 'navigation', label: 'Mob navigation')
      @script = script
      @cache_root = cache_root
      @cache_name = cache_name
      @label = label
      @model_sink = model_sink || ->(model) { SurviveEngine.set_navigation_model(model) }
      @mutex = Mutex.new
      @worker = nil
      @pid = nil
      @stopping = false
    end

    def start
      @mutex.synchronize do
        return if @stopping || @worker&.alive?

        @worker = Thread.new { prepare }
      end
    end

    def prepare
      digest = source_digest
      return if @installed_digest == digest

      @model_sink.call('')
      @installed_digest = nil
      root = @cache_root || Platform.cache_home
      root = Platform.cache_home if !root || root.empty? || (Platform.unix? && !root.start_with?('/'))
      cache = File.join(root, 'survive', @cache_name)
      # Готовые веса из кэша ставим без запуска Python: тренер нужен, только
      # когда Python-код изменился или модели ещё нет.
      if (weights = cached_weights(cache, digest))
        @model_sink.call(JSON.generate(weights))
        @installed_digest = digest
        return
      end
      pid = @mutex.synchronize do
        return if @stopping

        python = Platform.windows? ? (%w[python python3].find { |cmd| Platform.executable?(cmd) } || 'python') : 'python3'
        @pid = Process.spawn(python, '-I', @script, cache, in: File::NULL, close_others: true)
      end
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 120
      status = nil
      loop do
        result = @mutex.synchronize do
          waited = Process.waitpid2(pid, Process::WNOHANG)
          @pid = nil if waited
          waited
        end
        if result
          status = result[1]
          break
        end
        if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
          @mutex.synchronize do
            Process.kill('KILL', pid)
            Process.waitpid(pid)
            @pid = nil
          end
          raise 'trainer timed out'
        end
        sleep 0.2
      end
      raise "trainer exited with #{status.exitstatus || status.termsig}" unless status.success?

      model = read_model(File.join(cache, 'model.json'))
      raise 'training script changed or cache is stale' unless model.fetch('source_sha256') == digest &&
        source_digest == digest

      @model_sink.call(JSON.generate(model.fetch('weights')))
      @installed_digest = digest
    rescue StandardError => e
      @installed_digest = nil
      begin
        @model_sink.call('')
      rescue StandardError => reset_error
        warn "#{@label}: could not reset model: #{reset_error.message}"
      end
      warn "#{@label}: #{e.message}; using existing policy"
    ensure
      @mutex.synchronize { @pid = nil }
    end

    # SHA-256 скрипта тренера и общего модуля обучения — ровно тот же порядок,
    # что в mob_learning.source_digest: правка любого Python-файла сбрасывает кэш.
    def source_digest
      Digest::SHA256.hexdigest(File.binread(@script) + File.binread(SHARED_SOURCE))
    end

    def read_model(path)
      flags = File::RDONLY
      flags |= File::NOFOLLOW if defined?(File::NOFOLLOW)
      flags |= File::NONBLOCK if defined?(File::NONBLOCK)
      content = File.open(path, flags) do |file|
        raise 'model is not a regular file' unless file.stat.file?

        file.read(MAX_MODEL_BYTES + 1)
      end
      raise 'model file too large' if content.bytesize > MAX_MODEL_BYTES

      JSON.parse(content)
    end

    # Кэш годится без запуска Python, если каталог приватный и принадлежит
    # пользователю (как требует тренер), а веса совпадают по дайджесту и форме.
    def cached_weights(cache, digest)
      info = File.lstat(cache)
      return nil unless info.directory? && info.uid == Process.uid && (info.mode & 0o077).zero?

      model = read_model(File.join(cache, 'model.json'))
      weights = model.fetch('weights')
      return nil unless model.fetch('source_sha256') == digest && valid_weights?(weights)

      weights
    rescue StandardError
      nil
    end

    def valid_weights?(weights)
      weights.is_a?(Array) && weights.length == FEATURE_COUNT &&
        weights.all? { |value| value.is_a?(Numeric) && value.to_f.finite? && value.abs <= 10_000 }
    end

    def shutdown
      worker = @mutex.synchronize do
        @stopping = true
        begin
          Process.kill('KILL', @pid) if @pid
        rescue Errno::ESRCH
          nil
        end
        @worker
      end
      worker&.join
    end
  end

  @default_worker = Worker.new

  def self.start
    @default_worker.start
  end

  def self.shutdown
    @default_worker.shutdown
  end
end

at_exit { MobNavigation.shutdown }
