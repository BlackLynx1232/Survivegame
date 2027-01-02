# frozen_string_literal: true

require 'fileutils'
require_relative '../lib/mob_navigation'
require 'minitest/autorun'

class MobNavigationWorkerTest < Minitest::Test
  def test_nonblocking_single_worker_dynamic_loading_and_failure_fallback
    fixture = File.expand_path("../rust_engine/target/navigation-worker-#{Process.pid}", __dir__)
    Dir.mkdir(fixture, 0o700)
    script = File.join(fixture, 'trainer.py')
    shared = MobNavigation::SHARED_SOURCE
    File.write(script, <<~PY)
      import hashlib, json, os, sys, time
      time.sleep(1)
      os.makedirs(sys.argv[1], mode=0o700, exist_ok=True)
      digest = hashlib.sha256(open(__file__, "rb").read() + open(#{shared.inspect}, "rb").read()).hexdigest()
      with open(os.path.join(sys.argv[1], "model.json"), "w") as f:
          json.dump({"source_sha256": digest, "weights": [1,2,3,4,5,6,7,8]}, f)
    PY
    models = []
    worker = MobNavigation::Worker.new(script: script, cache_root: fixture,
                                       model_sink: ->(model) { models << model })
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    thread = worker.start
    4.times { assert_nil worker.start }
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 0.5
    thread.join
    assert_equal ['', '[1,2,3,4,5,6,7,8]'], models

    # Второй воркер (как после перезапуска игры) берёт готовые веса из кэша и
    # не запускает Python: скрипт спит секунду, а подготовка занимает мгновения.
    cached = []
    second = MobNavigation::Worker.new(script: script, cache_root: fixture,
                                       model_sink: ->(model) { cached << model })
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    second.start.join
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 0.5,
                    'готовый кэш весов ставится без запуска тренера'
    assert_equal ['', '[1,2,3,4,5,6,7,8]'], cached
    second.shutdown

    File.write(script, "raise RuntimeError('intentional test failure')\n")
    _out, err = capture_io { worker.start.join }
    assert_match(/using existing policy/, err)
    assert_equal '', models.last
  ensure
    worker&.shutdown
    FileUtils.remove_entry(fixture) if fixture && File.directory?(fixture)
  end
end
