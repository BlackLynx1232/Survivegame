# frozen_string_literal: true

require_relative 'platform'

root = File.expand_path('..', __dir__)
engine_library = Platform.engine_library_path(root)
unless File.file?(engine_library)
  command = Platform.windows? ? 'bin\\build-rust-engine.bat' : 'bash bin/build-rust-engine'
  vendor = File.join('vendor', Platform.engine_vendor_tag)
  raise LoadError,
        "Rust engine is not built (#{engine_library}); run `#{command}` " \
        "or put a prebuilt library into #{vendor}/"
end

require engine_library
