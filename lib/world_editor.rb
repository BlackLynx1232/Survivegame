# frozen_string_literal: true

require_relative 'ui_scale'

class WorldEditor
  include Glimmer

  def initialize(translate:, on_save:, on_close:)
    @translate = translate
    @on_save = on_save
    @on_close = on_close
  end

  def show(world)
    @world = world
    build_window unless @window
    @name_entry.text = world.fetch('name')
    @keep_checkbox.checked = world.fetch('settings', {}).fetch('keep_inventory', false)
    @window.send_to_libui('show')
  end

  private

  def close
    @window.hide
    @on_close.call
  end

  def build_window
    @window = window(@translate.call('Редактировать мир'), UiScale.scaled(420), UiScale.scaled(200)) {
      margined true
      vertical_box {
        padded true
        label(@translate.call('Название мира'))
        @name_entry = entry
        @keep_checkbox = checkbox(@translate.call('Сохранять инвентарь'))
        horizontal_box {
          padded true
          button(@translate.call('Сохранить')) {
            on_clicked do
              begin
                @on_save.call(@world.fetch('id'), @name_entry.text, @keep_checkbox.checked?)
                close
              rescue StandardError => error
                msg_box(@translate.call('Ошибка сохранения мира'), error.message)
              end
            end
          }
          button(@translate.call('Отмена')) {
            on_clicked do
              close
            end
          }
        }
      }
      on_closing { close; false }
    }
  end
end
