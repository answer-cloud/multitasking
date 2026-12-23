# frozen_string_literal: true

class AddTimeZoneToUsers < ActiveRecord::Migration[8.1]
  def change
    # The zone the person's browser last reported. See SetsTimeZone.
    add_column :users, :time_zone, :string
  end
end
