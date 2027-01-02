# frozen_string_literal: true

require "rails_helper"

# The iOS app is a web view around the same pages a browser gets, and says who
# it is in its user agent. These are the few places the server answers it
# differently.
RSpec.describe "The iOS app" do
  let(:ios) do
    { "User-Agent" => "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 " \
                      "(KHTML, like Gecko) Mobile/15E148 Done iOS; Hotwire Native iOS; Turbo Native iOS; " \
                      "bridge-components: []" }
  end

  describe "asking for a page while signed out" do
    it "is told 401 rather than redirected, because a web view follows a redirect without telling the app" do
      get dashboard_path, headers: ios

      expect(response).to have_http_status(:unauthorized)
    end

    it "still redirects a browser to the sign-in form" do
      get dashboard_path

      expect(response).to redirect_to(new_user_session_path)
    end

    it "still redirects a form the app sends, which Turbo follows and reports" do
      post tasks_path, params: { task: { title: "Sent after the session ran out" } }, headers: ios

      expect(response).to redirect_to(new_user_session_path)
    end

    it "still shows the sign-in form again after a wrong password" do
      user = create(:user, :with_team)

      post user_session_path, params: { user: { email: user.email, password: "not-the-password" } }, headers: ios

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Invalid email or password")
    end
  end

  describe "the front door" do
    it "sends a signed-out app from the home page to the sign-in form, never to the page that sells it" do
      get root_path, headers: ios

      expect(response).to redirect_to(new_user_session_path)
    end

    it "hides Sign in with Google even when it is configured, because Google refuses a web view" do
      with_google_sign_in_enabled

      get new_user_session_path, headers: ios
      expect(response.body).not_to include("Continue with Google")

      get new_user_registration_path, headers: ios
      expect(response.body).not_to include("Continue with Google")
    end

    it "remembers a sign-in without asking" do
      get new_user_session_path, headers: ios

      page = Nokogiri::HTML(response.body)
      expect(page.at("input[type=hidden][name='user[remember_me]']")["value"]).to eq("1")
      expect(response.body).not_to include("Stay signed in on this device")
    end

    it "remembers a new account, which a browser's sign-up does not" do
      account = { email: "phone@example.com", password: "password1234", password_confirmation: "password1234" }

      post user_registration_path, params: { user: account }, headers: ios
      expect(cookies["remember_user_token"]).to be_present

      delete destroy_user_session_path
      post user_registration_path, params: { user: account.merge(email: "laptop@example.com") }
      expect(cookies["remember_user_token"]).to be_blank
    end
  end

  describe "a page" do
    let(:tenant) { create_tenant }

    before { sign_in tenant.owner }

    it "leaves out the masthead and the footer, which the app draws for itself" do
      get dashboard_path, headers: ios

      page = Nokogiri::HTML(response.body)
      expect(page.at("body")["class"]).to include("is-native")
      expect(page.at("header.masthead")).to be_nil
      expect(page.at("footer.footer")).to be_nil
    end

    it "keeps both for a browser" do
      get dashboard_path

      page = Nokogiri::HTML(response.body)
      expect(page.at("body")["class"].to_s).not_to include("is-native")
      expect(page.at("header.masthead")).to be_present
      expect(page.at("footer.footer")).to be_present
    end
  end

  describe "the menu" do
    let(:tenant) { create_tenant }

    def rows = Nokogiri::HTML(response.body).css(".menu-list__item").map { |row| row.text.strip.presence || row["value"] }

    it "requires authentication" do
      get menu_path

      expect(response).to redirect_to(new_user_session_path)
    end

    it "lists everything the tab bar has no room for, and nothing the tab bar already holds" do
      sign_in tenant.member

      get menu_path, headers: ios

      expect(rows).to include("Usage", "Connect agents", "Members", "New team", "Account settings", "Sign out")
      expect(rows).not_to include("To do", "Team", "Done pile", "Projects")
    end

    it "offers team settings to an owner and not to a member" do
      sign_in tenant.owner
      get menu_path, headers: ios
      expect(rows).to include("Team settings")

      sign_in tenant.member
      get menu_path, headers: ios
      expect(rows).not_to include("Team settings")
    end

    # Apple lets an app go with a service paid for on the web only while the
    # app itself takes no money. The owner may see billing — the policy has not
    # changed — but the app never shows the way there.
    it "keeps billing off the menu in the app, for the owner too" do
      sign_in tenant.owner

      get menu_path, headers: ios
      expect(rows).not_to include("Billing")

      get edit_team_path(tenant.team), headers: ios
      expect(response.body).not_to include(billing_subscription_path)

      get team_members_path(tenant.team), headers: ios
      expect(response.body).not_to include(billing_subscription_path)
    end

    it "keeps billing on the menu in a browser" do
      sign_in tenant.owner

      get menu_path
      expect(rows).to include("Billing")

      get edit_team_path(tenant.team)
      expect(response.body).to include(billing_subscription_path)
    end

    it "offers the other teams somebody belongs to, and only those" do
      other = create_tenant(name: "Contoso")
      stranger = create_tenant(name: "Fabrikam")
      create(:membership, user: tenant.member, team: other.team, role: :member)
      sign_in tenant.member

      get menu_path, headers: ios

      expect(response.body).to include("Switch to Contoso")
      expect(response.body).not_to include(stranger.team.name)
    end
  end
end
