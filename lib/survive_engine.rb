# frozen_string_literal: true

require_relative 'platform'

root = File.expand_path('..', __dir__)
engine_library = Platform.engine_library_path(root)
unless File.file?(engine_library)
  command = Platform.windows? ? 'bin\\build-rust-engine.bat' : 'bash bin/build-rust-engine'
  raise LoadError, "Rust engine is not built (#{engine_library}); run `#{command}` first"
end

require engine_library
