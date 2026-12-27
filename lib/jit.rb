# frozen_string_literal: true

# JIT-компилятор CRuby включается по требованию — уже после запуска игры
# (открытия мира), а не флагом `--yjit` на старте процесса. Так запуск
# приложения остаётся быстрым, а горячие Ruby-методы игры компилируются
# на лету. На Ruby 3.3+ это `RubyVM::YJIT.enable`; если сборка без YJIT,
# пробуем RJIT; иначе тихо работаем в интерпретаторе.
module SurviveJit
  module_function

  def yjit_backend
    return nil unless defined?(RubyVM::YJIT)

    yjit = RubyVM::YJIT
    return nil unless yjit.respond_to?(:enable)

    { name: 'YJIT', backend: yjit }
  end

  def rjit_backend
    return nil unless defined?(RubyVM::RJIT)

    rjit = RubyVM::RJIT
    return nil unless rjit.respond_to?(:enable)

    { name: 'RJIT', backend: rjit }
  end

  def backend
    yjit_backend || rjit_backend
  end

  def available?
    !backend.nil?
  end

  def enabled?
    return true if @active

    target = backend
    return false unless target

    ruby_jit = target[:backend]
    return true unless ruby_jit.respond_to?(:enabled?)

    ruby_jit.enabled? == true
  rescue StandardError
    false
  end

  # Идемпотентно включает JIT (YJIT в приоритете). Возвращает true, если JIT
  # действительно активен. Никогда не бросает исключений: при неудаче игра
  # продолжает работать без JIT.
  def enable!(preferred = backend)
    return @active if @active
    return false if ENV['SURVIVE_JIT'] == '0'
    return false unless preferred

    ruby_jit = preferred[:backend]
    begin
      ruby_jit.enable if ruby_jit.respond_to?(:enable)
      active = ruby_jit.respond_to?(:enabled?) ? ruby_jit.enabled? == true : true
      @name = preferred[:name] if active
      @active = active
    rescue StandardError => error
      @last_error = error.message
      @active = false
    end
    @active || false
  end

  def name
    return @name if @active && @name
    return nil unless enabled?

    backend[:name]
  end

  def last_error
    @last_error
  end

  def label
    if enabled?
      "JIT: #{name} вкл"
    elsif available?
      "JIT: выкл (#{backend[:name]} доступен)"
    else
      'JIT: недоступен (Ruby без YJIT)'
    end
  end

  # Сброс только для тестов.
  def reset_for_tests!
    @active = nil
    @name = nil
    @last_error = nil
  end
end
