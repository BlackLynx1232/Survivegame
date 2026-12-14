# frozen_string_literal: true

engine_library = File.expand_path('../rust_engine/target/release/survive_engine', __dir__)
unless File.file?("#{engine_library}.so")
  raise LoadError, "Rust engine is not built; run `bash bin/build-rust-engine` first"
end

require engine_library
