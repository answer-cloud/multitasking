# Multitasking

An opinionated Ruby on Rails SaaS starter. Authentication, team multi-tenancy,
per-seat Stripe billing, background jobs, a design system and a platform admin
area — assembled once so the next project starts at the interesting part.

It is a Rails application first and a template second. There is no framework on
top of Rails, no DSL to learn, and no magic that has to be understood before you
can read a controller.

```
Ruby 3.4  ·  Rails 8.1  ·  PostgreSQL  ·  Redis  ·  Hotwire  ·  esbuild  ·  SASS
```

## Quickstart

```bash
bin/setup
```

That checks your Ruby and Node versions, installs dependencies, generates
development credentials, prepares the database, seeds it, and builds the assets.
Then:

```bash
bin/dev
```

Open <http://localhost:3000> and sign in with any seeded account — the password
for all of them is `password1234`:

| Account | What it shows you |
|---|---|
| `alice@example.com` | Owner of Northwind Traders, with a subscription |
| `bob@example.com` | Owner of Contoso Industries, no subscription |
| `carol@example.com` | Admin in one team, member in another — switch teams to watch the data change |
| `admin@example.com` | Platform admin. Visit `/admin` |

Development mail is captured at <http://localhost:3000/dev/letter_opener>.

### Commands

| Command | Does |
|---|---|
| `bin/setup` | Prepare a development environment. Safe to re-run |
| `bin/dev` | Web server, JS watcher, CSS watcher, Sidekiq. `PORT=3001 bin/dev` to move ports |
| `bin/test` | RSpec. Arguments pass through: `bin/test spec/policies` |
| `bin/lint` | RuboCop, Brakeman, bundler-audit. `--fix` to autocorrect |
| `bin/ci` | Everything CI runs, in the same order |
| `bin/rename-app "Acme CRM"` | Turn this starter into a new application |

### Conventions

Two documents, and they do not overlap. [SKILL.md](SKILL.md) is the
architectural contract — tenant scoping, Pundit, services, the Stripe webhook,
secrets. [STYLE.md](STYLE.md) is the style guide — naming, comments, and the
idioms used in controllers, ERB, Stimulus, SASS and specs. Mechanical formatting
belongs to neither; `.rubocop.yml` owns it and `bin/lint` enforces it.

The design system has a third form: **`/styleguide`** renders it from itself —
real components, the real stylesheet, the real Stimulus controllers, so it cannot
drift. Open in development and test; platform admins only in production.

## The one rule that matters

Every record belongs to a team, and **every query starts from the team**:

```ruby
# never
Project.find(params[:id])

# always
current_team.projects.find(params[:id])
```

A record belonging to another team is therefore not *forbidden* — it does not
exist for this request. `find` raises `RecordNotFound` and Rails renders 404.
That is both the honest answer and the safe one: a 403 would confirm the record
exists.

Pundit runs on top of this, answering a different question:

> **Tenant scoping** decides *which records exist for you.*
> **Pundit** decides *what you may do with them.*

Both always apply. Neither substitutes for the other. `spec/models/tenant_scoping_spec.rb`
fails the build if a model gains a `team_id` without including `TenantScoped`,
and `spec/support/shared_examples/tenant_isolation.rb` is applied to every
tenant-owned resource.

## Architecture

```
app/
  controllers/   HTTP only. Thin. Start every query from current_team
  models/        Records, validations, and invariants that must always hold
  policies/      Pundit. All role logic lives here and nowhere else
  services/      Multi-step operations. Return a Result, never raise for flow
  queries/       Reads too involved for a scope
  jobs/          Sidekiq. Every job is safe to run twice
  mailers/       HTML and plain text, always delivered via Active Job
  views/         Server-rendered ERB. Turbo for navigation
  javascript/    Stimulus controllers, registered explicitly
  assets/stylesheets/  SASS design system
```

### Authentication

Devise, without `:confirmable`. **Email addresses are not verified** — an
account works the moment it is created, and there is no confirmation step
between signing up and using the product.

That is a deliberate onboarding trade-off, and it has consequences worth
knowing before you ship:

- Anyone can sign up with an address they do not control
- A typo'd address means password reset silently goes to a stranger
- Changing an account's email is not verified either

Two things compensate. `config.send_email_changed_notification` is on, so the
*previous* address is told whenever the email changes — a hijacked account
still produces a signal its real owner can act on. And password reset remains
token-based, so it proves control of the address at the moment it matters.

To require verification again: add `:confirmable` back to `User`, restore the
four columns (the `RemoveConfirmableFromUsers` migration reverses cleanly), and
set `config.allow_unconfirmed_access_for = 0.days`.

### Roles

A `Membership` gives a user a role in one team: `owner`, `admin`, or `member`.
The enum values are ordered (`member: 0, admin: 1, owner: 2`) so policies can
ask `membership.at_least?(:admin)` instead of listing role names.

A team always has at least one owner. That invariant is enforced on the model,
so it holds no matter which service, console session, or future controller
tries to break it.

### Services

A service is for a multi-step operation that touches more than one model or
talks to the outside world. A one-line `record.update!` is not a service.

```ruby
result = Teams::InviteMember.call(team:, email:, role:, invited_by:)
result.success? ? result.value : result.error
```

`ApplicationService` is about twenty lines. There is no dry-rb, no step DSL, and
no result monad beyond `Result#success?`.

### Frontend

Server-rendered ERB, Turbo Drive for navigation, Turbo Frames and Streams for
partial updates, and eight Stimulus controllers for the rest: `dropdown`,
`modal`, `tabs`, `clipboard`, `autosubmit`, `toggle`, `flash`, and
`rich-text-editor`.

esbuild bundles the JavaScript, so a real npm package can be added when one
earns its place. TipTap (ProseMirror) is the one that has: the rich text editor
on a project's description, with a floating toolbar, a `/` block menu, tables,
YouTube embeds and pictures uploaded to Active Storage — S3 in production. What
it produces is sanitised by `RichText` on the way in and the way out. There is
no SPA, no React or Vue, and no Tailwind.

### Styling

SASS, organised as `abstracts/` (tokens, mixins, breakpoints), `base/`,
`components/`, and `pages/`. `application.scss` is a manifest and nothing else —
the import order is part of the design, so there is no glob.

The look is OpenAI's, the way ChatGPT is dressed: a white page, near-black
ink, neutral greys, no accent colour, pill buttons, round corners, no
gradients, no decorative shadows. Change `abstracts/_variables.scss` and the whole
application follows, including dark mode. `/styleguide` shows every token and
component, rendered from the real stylesheet.

Type is one voice: the reader's own system sans, for headings and the
interface alike, with mono kept for code and keys. The app downloads no font.
The public home page keeps its own look and its own serif, **Source Serif 4**,
self-hosted in `app/assets/fonts` — one variable file, fingerprinted by
Propshaft and preloaded in that page's layout. Nothing is fetched from a font
CDN: that would be a render-blocking third-party request, and serving Google
Fonts from Google exposes visitor IPs in a way EU courts have found to be a
GDPR problem.

Email uses the same system sans, so it needs no font either.

## The iOS app

`ios/` holds a [Hotwire Native](https://native.hotwired.dev) app: a tab bar and
navigation drawn by iOS, around these same pages in a web view. It has no API
of its own — a page built for the web is already a screen in the app.

Open `ios/Done.xcodeproj` in Xcode and press Run with the Rails server up.
[ios/README.md](ios/README.md) covers the rest; SKILL.md §4 covers what the
server does differently for it.

### Notifications

The app tells its owner when a task lands on their list that they did not put
there: an agent finished a turn or needs them, or a colleague gave them
something. Apple delivers these, and needs to know the server is allowed to
ask. That takes a paid Apple Developer account, and it is **off until the key
is in credentials** — devices still register, and nothing is sent.

1. In the Apple Developer account, under Certificates, Identifiers & Profiles
   → Keys, make a key with **Apple Push Notifications service** ticked.
   Download its `.p8` file. Apple offers it once.
2. Put it in credentials, for each environment that should send:

   ```yaml
   apns:
     key_id: "ABC123DEFG"      # beside the key on the Keys page
     team_id: "DEF456GHIJ"     # top right of the developer account
     key: |
       -----BEGIN PRIVATE KEY-----
       …the whole .p8 file…
       -----END PRIVATE KEY-----
   ```

   Quote the two ids: an id made only of digits is otherwise read as a number.
3. Sign the app with the same team ([ios/README.md](ios/README.md)).

One key serves both of Apple's push services. A build run from Xcode is sent
to through the sandbox one and a build from TestFlight or the App Store
through production; the app says which it is when it registers.

The bundle id is the only other setting. It is `site.ansr.done`; set
`APNS_TOPIC` if yours differs.

## Billing

Billing belongs to the **team**, never to a user. Subscriptions are **per seat**:
the Stripe quantity always equals the team's member count.

Plans are declared in `config/plans.yml`. That file is checked in, not secret —
which is exactly why the Stripe price ids it names are resolved
from credentials at call time, so test and live ids can differ per environment.

### The webhook contract

`Billing::WebhooksController` is the thinnest controller in the application. It
does five things in a fixed order:

1. Verify the Stripe signature. Unsigned or tampered ⇒ **400**, nothing else runs.
2. Insert the event id. A unique index makes a redelivery fail — that failure is
   how a duplicate is recognised.
3. Enqueue `Billing::ProcessStripeEventJob`.
4. Return **200** quickly, so Stripe does not retry.
5. Never touch `Current`. There is no user and no team on this request.

`Billing::ProcessStripeEvent` is the only writer of local subscription state, so
`Team#subscription_active?` is a local read and no request ever depends on
Stripe being reachable.

**A browser redirect is never proof of payment.** `/billing/checkout/success` is
a URL anyone can visit; it says the subscription is being confirmed and waits for
the webhook to say otherwise.

### Testing billing locally

Put your Stripe **test** keys in development credentials:

```bash
bin/rails credentials:edit --environment development
```

```yaml
stripe:
  publishable_key: pk_test_…
  secret_key: sk_test_…
  webhook_secret: whsec_…     # printed by `stripe listen`
  prices:
    starter_monthly: price_…
    pro_monthly: price_…
```

Then forward webhooks:

```bash
stripe listen --forward-to localhost:3000/billing/webhooks
```

Run a checkout, confirm the subscription row appears only after the webhook
lands, then `stripe events resend <id>` and confirm nothing changes twice.

## Slack

React to any Slack message with 📌 (`:pushpin:`) and it becomes a task,
linked back to the message. Or copy a message's link in Slack (**Copy link**)
and paste it into the quick-add box: with Slack connected it becomes the same
task, and without it the link is kept. Slack's own To-dos list has no public
API, so a reaction or a link is the way in.

1. Open **Connections** as an admin. With no Slack keys in credentials it
   shows a Slack app manifest with this server's addresses filled in.
2. At [api.slack.com/apps](https://api.slack.com/apps) choose **Create New
   App → From a manifest**, pick your workspace, and paste it.
3. Copy the client id, client secret and signing secret from the app's
   **Basic Information** page into credentials under `slack:`, and deploy.
   Put the client id in quotes (`client_id: "1234.5678"`): unquoted, YAML
   reads it as a number and rounds it, and Slack answers "Invalid client_id".
4. Slack checks the events URL with the signing secret, so it could not
   verify it before step 3. Under **Event Subscriptions**, press **Retry**.
5. Each person presses **Connect Slack** on the Connections page.

The app asks only for user scopes. It acts as each person who connects, reads
only the messages they pin or paste, and keeps their token encrypted. Slack signs
every event and `Slack::EventsController` refuses anything unsigned or older
than five minutes.

## Asking what you did, and adding tasks (MCP)

`/mcp` is a Model Context Protocol server with two tools. `what_i_did` reads
the tasks the signed-in person ticked off on a day, or over a run of days, in
every team they are on. `add_task` puts a task on their list, or a
colleague's — the way in for assistants that cannot run the hook: Claude on the
web, Claude cloud sessions and ChatGPT. Paste the address into Claude, ChatGPT,
Claude Code, Codex or Antigravity — the Connections page has the steps — and
ask "what did I do yesterday?" or "add that to my list" in any chat.

There is no token to copy and nothing to configure. The app finds
`/.well-known/oauth-protected-resource`, registers itself, and sends the person
to a consent page here; `OauthGrant` holds what they agreed to, as digests only.
It is OAuth 2.1 with PKCE and no client secrets. Access tokens last an hour and
refresh tokens change on every use. Each person disconnects their own apps on
the Connections page. A day is cut in the team's time zone
(**Team settings**), because there is no browser to ask.

## What the agents used

`/usage` shows how much of their weekly limit each person has used in Claude
Code, Codex and Antigravity, and the tokens behind it over the last seven days.
Admins see the whole team; anybody else sees their own.

None of it is measured here. The hook (`script/agent-hook`) reads each agent's
own transcript when a turn ends and posts totals to `/inbox/usage` with the
person's inbox token: tokens a day, and the limit as it stands. Totals, not
additions, so `Agents::RecordUsage` can take the same report twice.

| Agent | Tokens | Weekly limit |
|---|---|---|
| Claude Code | From the session transcript and its subagents' | Only through a status line: `script/agent-statusline` notes down what Claude Code tells it and the hook sends that on |
| Codex | From the thread's rollout file | From the same file |
| Antigravity | From the conversation transcript | Not reported: Antigravity does not write it anywhere the hook can read |

A limit is the agent's word from the last turn it finished, not a live reading,
and a window that has reset since is shown as unused. Somebody running a hook
from before this page existed reports nothing until they run the install command
on the Connections page again.

A session is reported when one of its turns ends, so a new install shows nothing
until then. `agent-hook catch-up` sends what the last seven days' sessions used
in one go: usage only, no tasks, and safe to run twice.

Claude Code tells its status line the plan's limits and the desktop app runs no
status line. There the limit comes from a scheduled task in the app, which asks
the app for the limits and writes the same file the status line would. Its
prompt has the line `Done: no task`: a Claude Code session whose first message
has that line puts nothing on anybody's list when it finishes, though it still
says so when it is stuck waiting, and its usage is still counted.

The evening summary's own API cost is a separate thing, shown to platform admins
under `/admin`.

## Credentials and configuration

The split is deliberate:

| Goes in | What |
|---|---|
| **Rails credentials** (encrypted, committed) | Stripe keys, Stripe webhook secret, Stripe price ids, Sentry DSN, the production `app_host`, and — optionally — `google.{client_id,client_secret}`, `anthropic.api_key`, `slack.{client_id,client_secret,signing_secret}` and `apns.{key_id,team_id,key}` |
| **Environment variables** (`.env.example`) | `DATABASE_URL`, `REDIS_URL`, ports, thread counts, AWS region and bucket |
| **Nowhere** | AWS access keys — see below |

Credentials are per-environment: `config/credentials/development.yml.enc` and
`config/credentials/production.yml.enc`. Their `.key` files are gitignored and
must never be committed. Production supplies `RAILS_MASTER_KEY` externally.

**This starter ships no credentials of its own.** An encrypted file whose key
is gitignored is unreadable to everyone who clones the repository, so shipping
one would only break `bin/setup` on first run. `bin/setup` generates
development credentials per machine, and `.gitignore` excludes `.enc` files
until `bin/rename-app` hands them over — after that your application commits
its own, which is the Rails convention and how production gets its secrets.

```bash
bin/rails credentials:edit --environment production
```

### AWS

There are **no AWS access keys anywhere in this repository** — not in code, not
in credentials, not in the environment. On EC2 the AWS SDK resolves credentials
from the instance IAM role, for both SES and S3. The role needs:

- `ses:SendEmail`, `ses:SendRawEmail`
- `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject`, `s3:ListBucket` on your bucket

## Deployment

Hatchbox on AWS EC2. There is no Docker and no Kamal, by design.

**Process types**

```
web:    bundle exec puma -C config/puma.rb
worker: bundle exec sidekiq -C config/sidekiq.yml
```

**Deploy steps**

```
bundle install
npm ci
npm run build && npm run build:css
bin/rails db:migrate
bin/rails assets:precompile
```

**Cron jobs**

Two, set up under the app's Cron Jobs in Hatchbox:

```
0 * * * *   bin/rails summaries:evening
0 * * * *   bin/rails usage:reset_reminders
```

It runs hourly and queues the day's summary for every team whose time has
passed 9pm, in the zone set on its team settings page. Sidekiq does the
writing, through Claude, with `anthropic.api_key` from credentials. With no
key the job runs and writes nothing. A missed hour is caught up by the next,
and running it twice writes one summary — see `Summaries::ScheduleEveningJob`.

The second emails each person a day before one of their agents' weekly limits
resets, saying how much is left. It is the last number the agent reported, so
it is as fresh as that. One email a limit a week, however often it runs — see
`Agents::RemindOfResetsJob`. Without the cron line nobody is emailed.

**Required environment variables**

| Variable | Notes |
|---|---|
| `RAILS_MASTER_KEY` | Decrypts `config/credentials/production.yml.enc`. The only secret the platform must hold |
| `DATABASE_URL` | Provided by Hatchbox |
| `REDIS_URL` | Sidekiq, cache, and Action Cable |
| `APP_HOST` | Optional. e.g. `app.example.com`, for mail links and `config.hosts`. Unset, `app_host` in credentials is used |
| `APP_PROTOCOL` | Optional. Defaults to `https` |
| `APP_FORMER_HOSTS` | Optional. Names the app used to live at, comma-separated. See **Moving to a new domain** |
| `MAILER_FROM` | Must be a verified SES identity |
| `SUPPORT_EMAIL` | Shown in security-related email |
| `AWS_REGION` | For SES and S3 |
| `S3_BUCKET` | Active Storage bucket |
| `RAILS_MAX_THREADS`, `WEB_CONCURRENCY` | Puma sizing |
| `SIDEKIQ_CONCURRENCY` | Defaults to 10 in production |
| `SENTRY_ENVIRONMENT` | Optional. The DSN itself lives in credentials |

Sidekiq's web UI is mounted at `/admin/sidekiq`, behind the same platform-admin
gate as the rest of `/admin`.

### Moving to a new domain

The domain is one variable, `APP_HOST`. Production serves that name and refuses
every other, so changing it alone cuts off everything set up under the old one:
each person's hook, each connector, Stripe and Slack. `APP_FORMER_HOSTS` is what
keeps them working. A page asked for under a former name is redirected to the
same page under `APP_HOST`; anything that is not a page — the hook, the
connectors, the webhooks — is answered where it asked. See
`RedirectsFormerHosts`.

1. Point the new name's DNS at the server, and add it under the app's
   **Domains** in Hatchbox beside the old one. Wait for its certificate.
2. Add the new name's addresses wherever a third party keeps a list: the Google
   OAuth client's redirect URI (`/users/auth/google_oauth2/callback`) and the
   Slack app's redirect URL (`/slack/connection/callback`). Add, do not replace.
3. In Hatchbox, set `APP_HOST` to the new name and `APP_FORMER_HOSTS` to the old
   one, and deploy.
4. Point Stripe's webhook endpoint (`/billing/webhooks`) and Slack's events URL
   (`/slack/events`) at the new name. Both keep arriving at the old one until
   you do.

Everybody signs in once more, because a session cookie belongs to one host.
Hooks and connectors keep working under the old name for as long as it stays in
DNS, in Hatchbox and in `APP_FORMER_HOSTS`. To retire it, each person runs the
install command on the Connections page again and adds the connector again at
its new address — then the old name can go from all three.

## Admin area

`/admin` is plain Rails — no admin framework. It lists users, teams,
memberships and subscription state, with search, and it is gated on
`User#admin` alone. Platform admin is staff access to this installation; it is
unrelated to team roles and grants nothing inside a team you do not belong to.

**Impersonation** is available for support, with these rails:

- Only a platform admin can start one, and **an admin can never be impersonated**
- Every start and stop writes an `ImpersonationEvent` — who, whom, IP, and when
- A red banner is visible on every page for the duration
- Blocked while impersonating: checkout, the Stripe portal, account deletion,
  team deletion, and re-entering the admin area
- Authority is re-checked on every request, not just when it starts

## Testing

```bash
bin/test                      # everything
bin/test spec/policies        # one directory
bin/test spec/foo_spec.rb:42  # one example
```

RSpec with Capybara, FactoryBot, shoulda-matchers and WebMock. Outbound HTTP is
blocked by default, so a spec that accidentally calls Stripe fails loudly.

The specs worth reading before writing your own:

| File | Why |
|---|---|
| `spec/models/tenant_scoping_spec.rb` | Fails the build if a model gains `team_id` without `TenantScoped` |
| `spec/support/shared_examples/tenant_isolation.rb` | The isolation contract, applied per resource |
| `spec/requests/billing/webhooks_spec.rb` | Real Stripe signatures, replay and tamper rejection, idempotency |
| `spec/requests/admin/impersonation_spec.rb` | Every impersonation safety rail |
| `spec/policies/policies_spec.rb` | Every policy, per role, permitted **and** forbidden |

Webhook specs sign their payloads with Stripe's own algorithm rather than
stubbing verification away — they exercise the real `construct_event` path.

## Starting a real project from this

Keep this repository as the template and generate apps from it. Two things make
that work: the rename is scripted, and the template stays connected so you can
pull improvements into apps you have already started.

### 1. Make it a template repository

On GitHub, **Settings → Template repository**. Then each new app is
**Use this template → Create a new repository**, which gives you a clean repo
with no inherited history.

If you would rather keep the history and the connection:

```bash
git clone <template-repo-url> acme-crm
cd acme-crm
git remote rename origin upstream
git remote add origin <new-repo-url>
```

### 2. Rename it

```bash
bin/rename-app "Acme CRM"
```

Rewrites the Ruby module (`Multitasking` → `AcmeCrm`), the database, cache and
cable names, the package name and the docs. It also deletes the template's
encrypted credentials, because a new application must have its own
`secret_key_base` rather than inherit one.

The product's *display* name is not scattered through templates — it lives at
`config.x.app_name` and views read it through the `app_name` helper, so the
script sets it in one place.

### 3. Set it up and check it

```bash
bin/setup
bin/ci
```

`bin/ci` passing on a fresh rename is the signal that nothing was missed.

### 4. Make it yours

- Replace `terms.html.erb` and `privacy.html.erb` before taking a payment
- Set your plans in `config/plans.yml` and your price ids in credentials
- Point `abstracts/_variables.scss` at your palette and type
- `dropdb multitasking_development multitasking_test` once you are happy

### Pulling template improvements into an existing app

This is the reason to keep the template as a real repository rather than a
one-time copy. When you fix something here — a security default, a gem bump, a
better spec helper — existing apps can take it:

```bash
git fetch upstream
git merge upstream/main        # or: git cherry-pick <sha>
```

Expect conflicts in anything you renamed or customised, and none in the parts
you have not touched. Two habits keep it manageable:

- **Make template fixes in the template**, then merge down. Fixing the same bug
  separately in three apps guarantees three different fixes.
- **Keep your changes additive** where you can. New files merge cleanly; edits
  to `application_controller.rb` do not.

If an app has diverged too far to merge, cherry-pick the specific commit. That
is still better than reimplementing it from memory.

## What this deliberately does not have

No Docker, no Kamal, no Tailwind, no React or Vue, no SPA, no admin framework,
no service-object DSL, no pagination gem, and no `default_scope` doing tenancy
invisibly. Each of those was considered and left out. `SKILL.md` explains why,
and is written for coding agents as much as for people.
