# frozen_string_literal: true

require_relative 'platform'
require 'fileutils'

root = File.expand_path('..', __dir__)
engine_library = Platform.engine_library_path(root)
unless File.file?(engine_library)
  command = Platform.windows? ? 'bin\\build-rust-engine.bat' : 'bash bin/build-rust-engine'
  vendor = File.join('vendor', Platform.engine_vendor_tag)
  raise LoadError,
        "Rust engine is not built (#{engine_library}); run `#{command}` " \
        "or put a prebuilt library into #{vendor}/"
end

load_library = engine_library
if Platform.windows? && engine_library.downcase.end_with?('.dll')
  # На Windows Ruby ищет расширения с DLEXT = .so, поэтому держим рядом
  # копию движка с расширением .so (создаётся автоматически при первом запуске).
  ruby_extension = engine_library.sub(/\.dll\z/i, '.so')
  unless File.file?(ruby_extension)
    begin
      FileUtils.cp(engine_library, ruby_extension)
    rescue StandardError
      nil
    end
  end
  load_library = ruby_extension if File.file?(ruby_extension)
end

require load_library
