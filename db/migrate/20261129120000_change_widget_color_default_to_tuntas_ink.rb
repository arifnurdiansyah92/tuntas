# New website inboxes start in the logo's ink; existing inboxes keep the color they have.
class ChangeWidgetColorDefaultToTuntasInk < ActiveRecord::Migration[7.2]
  def change
    change_column_default :channel_web_widgets, :widget_color, from: '#0E7A5F', to: '#0E1412'
  end
end
