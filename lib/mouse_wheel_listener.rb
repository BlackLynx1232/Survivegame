# frozen_string_literal: true

require 'fiddle'

class MouseWheelListener
  GDK_SCROLL_MASK = 1 << 21
  GDK_FOCUS_CHANGE_MASK = 1 << 14
  GDK_SCROLL_UP = 0
  GDK_SCROLL_DOWN = 1
  GDK_SCROLL_SMOOTH = 4

  def initialize(control, on_focus_lost: nil, &on_scroll)
    raise ArgumentError, 'scroll callback is required' unless on_scroll
    raise NotImplementedError, 'mouse wheel listener currently requires Linux GTK 3' unless RUBY_PLATFORM.include?('linux')

    @on_scroll = on_scroll
    @gtk = Fiddle::Handle.new('libgtk-3.so.0')
    @gdk = Fiddle::Handle.new('libgdk-3.so.0')
    @gobject = Fiddle::Handle.new('libgobject-2.0.so.0')
    @gtk_widget_add_events = function(@gtk, 'gtk_widget_add_events', [Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT], Fiddle::TYPE_VOID)
    @gdk_event_get_coords = function(@gdk, 'gdk_event_get_coords', [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT)
    @gdk_event_get_scroll_direction = function(@gdk, 'gdk_event_get_scroll_direction', [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT)
    @gdk_event_get_scroll_deltas = function(@gdk, 'gdk_event_get_scroll_deltas', [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT)
    @g_signal_connect_data = function(
      @gobject, 'g_signal_connect_data',
      [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP,
       Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT],
      Fiddle::TYPE_LONG
    )

    control_handle = LibUI::FFI.uiControlHandle(control)
    @widget = Fiddle::Pointer.new(control_handle.respond_to?(:to_i) ? control_handle.to_i : control_handle)
    @gtk_widget_add_events.call(@widget, GDK_SCROLL_MASK | GDK_FOCUS_CHANGE_MASK)
    @callback = Fiddle::Closure::BlockCaller.new(
      Fiddle::TYPE_INT,
      [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP]
    ) { |_widget, event, _data| handle_scroll_event(event) }
    @signal_id = @g_signal_connect_data.call(
      @widget, 'scroll-event', @callback, Fiddle::Pointer.new(0), Fiddle::Pointer.new(0), 0
    )
    raise 'failed to connect GTK scroll-event handler' if @signal_id.zero?

    if on_focus_lost
      @focus_callback = Fiddle::Closure::BlockCaller.new(
        Fiddle::TYPE_INT, [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP]
      ) { |_widget, _event, _data| on_focus_lost.call; 0 }
      focus_id = @g_signal_connect_data.call(
        @widget, 'focus-out-event', @focus_callback, Fiddle::Pointer.new(0), Fiddle::Pointer.new(0), 0
      )
      raise 'failed to connect GTK focus-out handler' if focus_id.zero?
    end
  end

  private

  def handle_scroll_event(event)
    direction = Fiddle::Pointer.malloc(Fiddle::SIZEOF_INT)
    return 0 if @gdk_event_get_scroll_direction.call(event, direction).zero?

    steps = case direction[0, Fiddle::SIZEOF_INT].unpack1('i')
            when GDK_SCROLL_UP then -1
            when GDK_SCROLL_DOWN then 1
            when GDK_SCROLL_SMOOTH then smooth_scroll_steps(event)
            else 0
            end
    return 0 if steps.zero?

    x_pointer = Fiddle::Pointer.malloc(Fiddle::SIZEOF_DOUBLE)
    y_pointer = Fiddle::Pointer.malloc(Fiddle::SIZEOF_DOUBLE)
    return 0 if @gdk_event_get_coords.call(event, x_pointer, y_pointer).zero?

    @on_scroll.call(
      x_pointer[0, Fiddle::SIZEOF_DOUBLE].unpack1('d'),
      y_pointer[0, Fiddle::SIZEOF_DOUBLE].unpack1('d'),
      steps
    )
    0
  end

  def smooth_scroll_steps(event)
    delta_x = Fiddle::Pointer.malloc(Fiddle::SIZEOF_DOUBLE)
    delta_y = Fiddle::Pointer.malloc(Fiddle::SIZEOF_DOUBLE)
    return 0 if @gdk_event_get_scroll_deltas.call(event, delta_x, delta_y).zero?

    delta = delta_y[0, Fiddle::SIZEOF_DOUBLE].unpack1('d')
    delta.positive? ? 1 : (delta.negative? ? -1 : 0)
  end

  def function(handle, name, arguments, result)
    Fiddle::Function.new(handle[name], arguments, result)
  end
end
