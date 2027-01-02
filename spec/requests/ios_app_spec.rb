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

  # The agents' desktop apps are on a computer. A button that opens one does
  # nothing on a phone, or worse: handing a task over marks it as the agent's
  # when no agent ever heard of it.
  describe "what only a computer can do" do
    let(:tenant) { create_tenant }
    let(:project) { create(:project, team: tenant.team, name: "storefront") }
    let!(:task) { create(:task, team: tenant.team, assignee: tenant.member, created_by: tenant.member, title: "Fix the login bug") }
    let!(:session_task) do
      create(:task, team: tenant.team, assignee: tenant.member, created_by: tenant.member, project: project,
                    title: "Review Claude: Fix the navbar", source: "claude", external_id: "session-1",
                    url: "claude://code/continue?session=local_abc123")
    end

    before { sign_in tenant.member }

    it "leaves the hand-off buttons out of a task's panel in the app" do
      get task_panel_path(task), headers: ios

      expect(response.body).not_to include("Complete on")
      expect(response.body).to include("Edit")
    end

    it "keeps them for a browser" do
      get task_panel_path(task)

      expect(response.body).to include("Complete on Claude", "Complete on Codex")
    end

    it "leaves out the way back to an agent's conversation, in the panel and on the task's page" do
      get task_panel_path(session_task), headers: ios
      panel = response.body
      get task_path(session_task), headers: ios

      expect(panel).not_to include("claude://")
      expect(response.body).not_to include("claude://")
    end

    it "keeps a link to the web, which a phone can open" do
      task.update!(url: "https://example.com/thread")

      get task_panel_path(task), headers: ios

      expect(Nokogiri::HTML(response.body).at_css("a[href='https://example.com/thread']")).to be_present
    end

    it "shows a project whose work is in an agent's app as a label, not a link to it" do
      get dashboard_path, headers: ios

      tag = Nokogiri::HTML(response.body).at_css(".project-tag")
      expect(tag.name).to eq("span")
      expect(tag.text).to eq("storefront")
      expect(response.body).not_to include("claude://")
    end

    it "keeps that link for a browser" do
      get dashboard_path

      expect(Nokogiri::HTML(response.body).at_css("a.project-tag")["href"]).to eq("claude://code/continue?session=local_abc123")
    end

    it "says to connect agents from a computer, and shows no command to run on a phone" do
      get connection_path, headers: ios

      expect(response.body).to include("Set up on your computer")
      expect(response.body).not_to include("curl", "bookmarks bar", "Connect Slack")
    end

    it "keeps the two panels that work anywhere: a new token, and the apps to disconnect" do
      get connection_path, headers: ios

      expect(response.body).to include("Make a new token", "Connected apps")
    end

    it "keeps the setup steps for a browser" do
      get connection_path

      expect(response.body).to include("1. Install the hook", "curl -fsSL")
      expect(response.body).not_to include("Set up on your computer")
    end

    it "tells the quick-add box what to say where there is no keyboard shortcut" do
      get dashboard_path, headers: ios

      form = Nokogiri::HTML(response.body).at_css("form#quick_add")
      expect(form["data-quick-add-listening-value"]).to include("tap the microphone")
      expect(form["data-quick-add-blocked-value"]).to include("Settings")
    end

    it "leaves the box its own words in a browser" do
      get dashboard_path

      expect(Nokogiri::HTML(response.body).at_css("form#quick_add")["data-quick-add-listening-value"]).to be_nil
    end
  end

  # The app leaves its push token in a cookie and the next request claims it.
  # See PushDevice for why it is a cookie and not a form.
  describe "the phone to notify" do
    let(:tenant) { create_tenant }
    let(:token) { "ab12" * 16 }

    # Into the cookie jar and not a Cookie header, which would replace the
    # session's cookie along with it.
    def with_phone(claim = "sandbox:#{token}")
      cookies[:push_device] = claim
      ios
    end

    it "belongs to whoever is signed in on it" do
      sign_in tenant.member

      get dashboard_path, headers: with_phone

      expect(tenant.member.push_devices.pluck(:token, :environment)).to eq([ [ token, "sandbox" ] ])
    end

    it "is claimed once, however many pages are asked for" do
      sign_in tenant.member

      3.times { get dashboard_path, headers: with_phone }

      expect(PushDevice.count).to eq(1)
    end

    it "is nobody's while nobody is signed in" do
      get new_user_session_path, headers: with_phone

      expect(PushDevice.count).to eq(0)
    end

    # The cookie is only the app's word. A browser has no phone to notify, and
    # one that says it has is not believed.
    it "is not taken from a browser that sends the same cookie" do
      sign_in tenant.member

      with_phone
      get dashboard_path

      expect(PushDevice.count).to eq(0)
    end

    it "is not made from a cookie that is not a token" do
      sign_in tenant.member

      [ "sandbox:not-hex", "staging:#{token}", token, "" ].each { |claim| get dashboard_path, headers: with_phone(claim) }

      expect(PushDevice.count).to eq(0)
    end

    it "moves to the next person to sign in on it, so the last one stops hearing" do
      create(:push_device, user: tenant.owner, token: token)
      sign_in tenant.member

      get dashboard_path, headers: with_phone

      expect(tenant.owner.push_devices).to be_empty
      expect(tenant.member.push_devices.pluck(:token)).to eq([ token ])
    end

    it "is forgotten when they sign out on it" do
      sign_in tenant.member
      get dashboard_path, headers: with_phone

      delete destroy_user_session_path, headers: with_phone

      expect(PushDevice.count).to eq(0)
    end

    # The phone is the admin's. Claimed while impersonating, it would get the
    # other person's notifications.
    it "is never claimed for somebody an admin is impersonating" do
      admin = create(:user, :admin)
      sign_in admin
      post admin_impersonations_path, params: { user_id: tenant.member.id }

      get dashboard_path, headers: with_phone

      expect(tenant.member.push_devices).to be_empty
    end
  end
end
