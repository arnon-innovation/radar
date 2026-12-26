class CreateLiveSearches < ActiveRecord::Migration[8.1]
  def change
    create_table :live_searches do |t|
      t.datetime :created_at, null: false, index: true
    end
  end
end
