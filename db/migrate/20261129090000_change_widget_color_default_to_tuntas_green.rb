class ChangeWidgetColorDefaultToTuntasGreen < ActiveRecord::Migration[7.2]
  def change
    change_column_default :channel_web_widgets, :widget_color, from: '#1f93ff', to: '#0E7A5F'
  end
end
