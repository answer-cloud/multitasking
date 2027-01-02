# frozen_string_literal: true

# The masthead's menu as a page of its own. The iOS app has a tab bar where the
# web has a dropdown, and its last tab opens here: everything the bar has no
# room for. The rows are the dropdown's own — see shared/_menu_items.
class MenusController < ApplicationController
  def show
    authorize current_team, :show?, policy_class: TeamPolicy
  end
end
