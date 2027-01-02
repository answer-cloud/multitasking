# frozen_string_literal: true

module Users
  # Devise's registrations, subclassed only so sign-up renders in the
  # application layout with the rest of the design system.
  #
  # Account updates and deletion are handled by AccountController, not here, so
  # they can require a password and run through Users::DeleteAccount.
  class RegistrationsController < Devise::RegistrationsController
    # Devise gives `remember_me` to its sessions controller only.
    include Devise::Controllers::Rememberable

    skip_team_requirement!

    layout "application"

    private

    # Signing up signs you in for the session, and a session ends when a
    # browser closes. The iOS app's ends when the phone tidies the app away,
    # which nobody chooses — so there a new account is remembered, as a
    # sign-in is.
    def sign_up(resource_name, resource)
      super
      remember_me(resource) if hotwire_native_app?
    end

    # Accounts are active immediately, so a new user is signed in and sent
    # straight to team creation by the dashboard's team requirement.
    def after_sign_up_path_for(_resource) = dashboard_path
  end
end
