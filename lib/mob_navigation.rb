# frozen_string_literal: true

require 'digest'
require 'json'
require_relative 'platform'

# The trainer is started only when a world opens, never from a game tick.
module MobNavigation
  SCRIPT = File.expand_path('../rust_engine/native/train_navigation.py', __dir__)

  class Worker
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
      digest = Digest::SHA256.file(@script).hexdigest
      return if @installed_digest == digest

      @model_sink.call('')
      @installed_digest = nil
      root = @cache_root || Platform.cache_home
      root = Platform.cache_home if !root || root.empty? || (Platform.unix? && !root.start_with?('/'))
      cache = File.join(root, 'survive', @cache_name)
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

      flags = File::RDONLY
      flags |= File::NOFOLLOW if defined?(File::NOFOLLOW)
      flags |= File::NONBLOCK if defined?(File::NONBLOCK)
      content = File.open(File.join(cache, 'model.json'), flags) do |file|
        raise 'model is not a regular file' unless file.stat.file?

        file.read(4097)
      end
      raise 'model file too large' if content.bytesize > 4096
      model = JSON.parse(content)
      raise 'training script changed or cache is stale' unless model.fetch('source_sha256') == digest &&
        Digest::SHA256.file(@script).hexdigest == digest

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
