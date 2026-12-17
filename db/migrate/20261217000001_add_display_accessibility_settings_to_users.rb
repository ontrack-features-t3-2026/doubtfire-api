# frozen_string_literal: true

class AddDisplayAccessibilitySettingsToUsers < ActiveRecord::Migration[8.0]
  def change
    change_table :users, bulk: true do |t|
      t.string :theme_preference, default: 'system', null: false
      t.string :text_size, default: 'medium', null: false
      t.boolean :dyslexia_font, default: false, null: false
      t.boolean :high_contrast, default: false, null: false
      t.boolean :reduced_motion, default: false, null: false
    end
  end
end
