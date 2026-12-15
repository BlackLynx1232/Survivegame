# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'open3'
require 'rbconfig'
require 'minitest/autorun'

class MobNavigationIntegrationTest < Minitest::Test
  def test_world_loads_real_trainer_and_validated_model
    fixture = File.expand_path("../rust_engine/target/navigation-integration-#{Process.pid}", __dir__)
    Dir.mkdir(fixture, 0o700)
    script = <<~'RUBY'
      require 'json'
      require_relative 'lib/game_session'
      session = GameSession.new('id' => '000000000000007b', 'directory' => ARGV.fetch(0))
      session.perform('tick')
      MobNavigation.instance_variable_get(:@default_worker).instance_variable_get(:@worker).join
      worker = MobNavigation.instance_variable_get(:@default_worker)
      path = File.join(ARGV.fetch(0), 'survive', 'navigation', 'model.json')
      model = JSON.parse(File.read(path))
      invalid = ['[1,2,3]', '[10001,0,0,0,0,0]'].map do |value|
        begin
          SurviveEngine.set_navigation_model(value)
          false
        rescue ArgumentError
          true
        end
      end
      session.perform('tick')
      puts JSON.generate('weights' => model.fetch('weights').length,
                         'digest_matches' => model.fetch('source_sha256') == worker.installed_digest,
                         'invalid' => invalid, 'ticks' => session.state.fetch('ticks'))
      session.close
    RUBY
    out, err, status = Open3.capture3({ 'XDG_CACHE_HOME' => fixture }, RbConfig.ruby, '-e', script, fixture,
                                     chdir: File.expand_path('..', __dir__))
    assert status.success?, err
    result = JSON.parse(out)
    assert_equal 6, result.fetch('weights')
    assert result.fetch('digest_matches')
    assert_equal [true, true], result.fetch('invalid')
    assert_equal 2, result.fetch('ticks')
  ensure
    FileUtils.remove_entry(fixture) if fixture && File.directory?(fixture)
  end
end
