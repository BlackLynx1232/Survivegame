# frozen_string_literal: true

require_relative 'ui_scale'

class SeedEditor
  include Glimmer

  def initialize(translate:, on_save:, on_close:)
    @translate, @on_save, @on_close = translate, on_save, on_close
  end

  def show(seed)
    build_window unless @window
    @seed_entry.text = seed == 'Случайный' ? '' : seed
    @window.send_to_libui('show')
  end

  private

  def close
    @window.hide
    @on_close.call
  end

  def build_window
    @window = window(@translate.call('Ключ генерации'), UiScale.scaled(420), UiScale.scaled(160)) {
      margined true
      vertical_box {
        padded true
        label(@translate.call('Оставьте пустым для случайного ключа'))
        @seed_entry = entry
        horizontal_box {
          padded true
          button(@translate.call('Сохранить')) {
            on_clicked do
              seed = @seed_entry.text
              if seed.bytesize > 256
                msg_box(@translate.call('Ключ генерации'), @translate.call('Ключ генерации слишком длинный'))
              else
                @on_save.call(seed.empty? ? 'Случайный' : seed)
                close
              end
            end
          }
          button(@translate.call('Отмена')) { on_clicked { close } }
        }
      }
      on_closing { close; false }
    }
  end
end
