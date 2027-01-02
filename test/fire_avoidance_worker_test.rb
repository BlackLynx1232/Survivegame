# frozen_string_literal: true

require 'fileutils'
require_relative '../lib/fire_avoidance'
require 'minitest/autorun'

class FireAvoidanceWorkerTest < Minitest::Test
  def test_fire_worker_uses_own_cache_subdir_and_model_sink
    fixture = File.expand_path("../rust_engine/target/fire-worker-#{Process.pid}", __dir__)
    Dir.mkdir(fixture, 0o700)
    script = File.join(fixture, 'trainer.py')
    shared = MobNavigation::SHARED_SOURCE
    File.write(script, <<~PY)
      import hashlib, json, os, sys
      os.makedirs(sys.argv[1], mode=0o700, exist_ok=True)
      digest = hashlib.sha256(open(__file__, "rb").read() + open(#{shared.inspect}, "rb").read()).hexdigest()
      with open(os.path.join(sys.argv[1], "model.json"), "w") as f:
          json.dump({"source_sha256": digest, "weights": [4.9, 1, -1, 0, 1, 1, 1, -1]}, f)
    PY
    models = []
    worker = MobNavigation::Worker.new(script: script, cache_root: fixture,
                                       cache_name: 'fire_avoidance', label: 'Fire avoidance',
                                       model_sink: ->(model) { models << model })
    worker.start.join
    assert File.file?(File.join(fixture, 'survive', 'fire_avoidance', 'model.json'))
    assert_equal ['', '[4.9,1,-1,0,1,1,1,-1]'], models

    File.write(script, "raise RuntimeError('intentional fire failure')\n")
    _out, err = capture_io { worker.start.join }
    assert_match(/Fire avoidance: .*using existing policy/, err)
    assert_equal '', models.last
  ensure
    worker&.shutdown
    FileUtils.remove_entry(fixture) if fixture && File.directory?(fixture)
  end
end
