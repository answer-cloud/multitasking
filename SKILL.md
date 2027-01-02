---
name: rails-saas-conventions
description: >
  Architectural rules for this Rails SaaS application — tenant scoping, Pundit,
  service objects, Turbo/Stimulus, SASS, Stripe, credentials, AWS via IAM roles,
  testing, and deployment. Read this before writing or modifying any code in
  this repository.
---

# Working in this codebase

This is a standard Rails 8 application with a small number of strong opinions.
It is not a framework. Almost everything you need is ordinary Rails, and the
right answer is usually the plainest one.

## Before you write anything

**Read the neighbours first.** Open the two or three files closest to what you
are about to change and match them — their naming, their comment density, their
structure. A correct change in the wrong idiom still makes the codebase worse.

**Prefer the simplest standard Rails implementation.** If the answer is a scope,
write a scope. Do not reach for a service object, a query object, a concern, or
a gem until the plain version has actually failed. Abstractions here earn their
place by solving a recurring problem that already exists — not one you expect.

**Do not add dependencies casually.** This application deliberately hand-rolls
pagination rather than take a gem with a moving API. Apply the same standard.

---

## 1. Tenant scoping — the rule everything else rests on

Every tenant-owned model includes `TenantScoped` (`app/models/concerns/`), which
gives it `belongs_to :team` and a presence validation.

**Every query starts from the team.**

```ruby
# NEVER
Project.find(params[:id])
Project.where(name: params[:q])

# ALWAYS
current_team.projects.find(params[:id])
current_team.projects.search(params[:q])
```

A record belonging to another team is then *not found*, not *forbidden*. Rails
raises `RecordNotFound` and `ApplicationController` renders **404**. This is
deliberate: a 403 would confirm the record exists.

Do not "fix" this by adding a `record.team == Current.team` check inside a
policy. If a policy needs that check, the controller scoped its query wrongly —
fix the controller.

There is **no `default_scope`** doing this invisibly, and there must not be. The
scoping is visible in every controller because that is what makes it auditable.

### When you add a tenant-owned model

1. `include TenantScoped`
2. Add a `team` reference with a foreign key and an index in the migration
3. Write a policy
4. Apply the shared example:

```ruby
it_behaves_like "a tenant-isolated resource" do
  let(:factory) { :thing }
  let(:member_path) { ->(record) { thing_path(record) } }
  let(:collection_path) { things_path }
  let(:update_params) { { thing: { name: "Hijacked" } } }
end
```

`spec/models/tenant_scoping_spec.rb` fails the build if a model has a `team_id`
and forgot the concern. Do not add a table to its exempt list without a comment
explaining why it is not tenant-owned.

### Current

`Current.user`, `Current.team`, `Current.membership`, `Current.true_user`. Set
once per request in `ApplicationController`. `true_user` differs from `user`
only during admin impersonation, and every audit record captures both.

Do not read `Current` from a model to make a decision the caller should have
passed in. `TenantScoped` uses it to *default* `team` on create, and that is the
extent of it.

---

## 2. Pundit

> **Tenant scoping** decides *which records exist for you.*
> **Pundit** decides *what you may do with them.*

Both always apply. `ApplicationController` verifies it: every `index` must call
`policy_scope`, every other action must call `authorize`. A controller that
legitimately does neither says so with `skip_authorization` / `skip_policy_scope`
— which is greppable, unlike silence.

**All role logic lives in policies.** If a controller or a view is asking
`membership.owner?` directly, that check has escaped its policy. Views ask
`policy(record).update?`, never `Current.membership.admin?`.

Roles are ordered (`member: 0, admin: 1, owner: 2`) so policies compare rather
than enumerate:

```ruby
def update? = admin_or_above?     # not: membership.admin? || membership.owner?
```

Money and destruction are owners-only, and additionally blocked while
impersonating:

```ruby
def checkout? = owner? && !impersonating?
```

---

## 2a. Authentication

Devise without `:confirmable`. **Email addresses are not verified.** An account
is usable the moment it is created.

Do not reintroduce a confirmation gate on sign-up without being asked — the
onboarding flow assumes a new user is signed in immediately and sent to team
creation.

Because addresses are unverified, do not treat `user.email` as proof of
identity or of control of that mailbox. If a feature needs a verified address
(billing disputes, a security-sensitive notification), verify it explicitly for
that feature rather than assuming Devise did.

`config.send_email_changed_notification` is on and must stay on: it is the only
signal a hijacked account gives its real owner.

### Sign in with Google

Devise `:omniauthable` with `omniauth-google-oauth2`, on when
`google.{client_id,client_secret}` are in credentials and off — button hidden,
nothing else changes — when they are blank. `users.google_uid` holds Google's
stable subject id under a partial unique index, and `Users::SignInWithGoogle` is
its only writer. Three things there are deliberate:

- **A signed-out Google sign-in never links to an existing account by email.**
  Addresses are unverified (above), so an account with that address is only a
  claim on it — and it may have been made by somebody who kept the password and
  is waiting for the real owner to arrive through Google and start working
  inside it. The callback refuses and says to sign in with the password and
  connect Google from the account page. That connect branch, reached while
  signed in, is the only way an existing user gains a `google_uid`; a sign-in
  matches on the uid alone, so a renamed Google address still reaches the same
  user.
- **A Google sign-up is a sign-up.** It lands the same way as the password form
  — signed in at once, stored location honoured, no mail — and carries a random
  password nobody knows. "Forgot your password?" is how such a user gets a real
  one; nothing else here needs to know the difference.
- **Disconnecting asks for the password**, because after it the password is the
  only way in. The request phase is POST-only (OmniAuth 2) and the form token on
  that POST is verified by `omniauth-rails_csrf_protection`; do not switch the
  button back to a link.

## 3. Service objects

A service is for a **multi-step operation** that touches more than one model or
talks to the outside world. `record.update!(name: x)` is not a service; leave it
in the controller.

```ruby
class Teams::InviteMember < ApplicationService
  def initialize(team:, email:, role:, invited_by:) = ...

  def call
    return failure_from(invitation) unless invitation.save
    success(invitation)
  end
end
```

- Always `.call(**kwargs)`, always returns `Result` (`success?`, `value`, `error`)
- Failures are returned, not raised — controllers re-render with the message
- Invariants that must *always* hold (a team keeps an owner) belong on the
  **model**, not in the service, so every caller inherits them
- Namespace by domain: `Teams::`, `Billing::`, `Users::`, `Admin::`, `Summaries::`

Do not add a step DSL, dry-rb, or a result monad. `ApplicationService` is
twenty lines and should stay that way.

---

## 4. Turbo and Stimulus

Server-rendered ERB is the default. Reach for JavaScript last.

- **Turbo Drive** for navigation — you get it for free, do not fight it
- **Turbo Frames** for partial updates and the modal
- **Turbo Streams** for flash messages and list updates
- **Stimulus** for browser behaviour that genuinely needs it

Seven controllers exist: `dropdown`, `modal`, `tabs`, `clipboard`, `autosubmit`,
`toggle`, `flash`. **Check whether one of them already does the job** before
writing a new one. Register new controllers explicitly in
`app/javascript/controllers/index.js` — there is no auto-loading, on purpose.

**Never**: React, Vue, a SPA router, client-side templating, or a component
framework. If a feature seems to need one, it almost certainly needs a Turbo
Frame.

esbuild is there so a genuine npm dependency can be added when one is warranted.
That is a considered decision, not a default.

**TipTap is that dependency.** The rich text editor — `Project#description` is
the worked example — is ProseMirror through `@tiptap/*`, driven by
`rich_text_editor_controller.js`; the toolbar, slash menu and popovers around it
are plain DOM classes in `app/javascript/editor/`, not a framework. Two hidden
fields carry the HTML and the editor's JSON, so the form works — and degrades —
like any other form.

Three rules come with it. **`RichText` is the only code that decides what of
that HTML may render**: it sanitises before the model saves and again in the
`rich_text` helper, against an allowlist that is the editor's vocabulary and
nothing more; an `<iframe>` survives only as a YouTube embed rebuilt from its id,
an `<img>` only with an http(s) source or one of our own Active Storage paths.
**Pictures are uploaded, not linked**: the editor posts a dropped, pasted or
chosen file to a per-record images endpoint (`Projects::ImagesController`),
which attaches it through `EditorImages` and answers with the address to put in
the text — so a rich text field belongs on a record that exists and that the
person may write to. And the editor's JSON (`content`) is a convenience for
reopening the editor, rebuilt from the HTML when absent, never the source of
truth.

### The iOS app

`ios/` is a Hotwire Native shell: a tab bar and navigation stacks drawn by iOS,
around these same pages in a web view. **There is no JSON API and there must
not be one for it** — a screen in the app is a page here, so a feature built
for the web is already in the app.

The app says who it is in its user agent, and `hotwire_native_app?` reads it.
The places the server answers it differently are few, and `spec/requests/
ios_app_spec.rb` is the list:

- The layout leaves out the masthead and footer and puts `.is-native` on
  `<body>`. A style only the app needs hangs off that class, beside the
  component it changes — never in a stylesheet of its own
- The masthead's menu is also a page, `/menu`, behind the app's last tab. Both
  render `shared/_menu_items`; add a row there, not in either caller
- **Signed out, a GET from the app gets 401, not a redirect**
  (`AuthenticationFailure`). A web view follows a redirect silently, and the
  sign-in form would appear under the tab bar as if it were a tab
- Sign in with Google is off in the app: Google refuses a web view
- **Nothing is sold in the app.** `billing_link?` hides the way to Stripe
  there. Apple allows an app to go with a service paid for on the web only
  while the app itself takes no money; do not add a link to checkout
- **Nothing that needs a computer is offered on a phone.** The agents'
  desktop apps are not there, so `desktop_agents?` leaves out the hand-off
  buttons and `openable?` the links back to a conversation; Connect agents
  says to set up on a computer. A new button that opens `claude://` or the
  like goes behind the same two helpers

**Notifications.** A task that lands on somebody's list is sent to their phone
when it is news to them: an agent reporting in, or a colleague giving them
something (`Task#news_to_owner?`). `Push::TaskArrivalJob.announce` queues the
job, which sends through Apple with `Push::Apns`. Three things to keep:

- The app does not post its push token. It leaves it in a cookie and
  `RegistersPushDevice` claims it — see `PushDevice` for why. Do not add an
  endpoint for it
- A `PushDevice` belongs to a person, not a team. The job checks the person is
  still on the task's team before it sends
- Blank credentials mean off. Nothing may depend on a notification arriving:
  the list is the record, and a phone is only told about it

Which pages come up as sheets, and which belong to somebody signed out, is
`ios/Done/path-configuration.json`. Setup is in [ios/README.md](ios/README.md).

---

## 5. Styling — SASS only

```
abstracts/   tokens, mixins, breakpoints — emit no CSS themselves
base/        element defaults
components/  reusable pieces, named for what they are
pages/       the few things truly specific to one screen
```

- Add new partials to `application.scss` by hand. The import order is part of
  the design; there is no glob
- Use the tokens in `abstracts/_variables.scss`. Do not hard-code a colour, a
  font size, a font weight, or a spacing value
- **Type is one voice.** The reader's own system sans, for headings
  (`--font-display`), the interface and whatever the person typed
  (`--font-body`). The app downloads no font. Mono (`--font-mono`) is for code
  and keys only, never a label. Do not add a webfont to the app, and never
  load one from a CDN — a third-party font request is render-blocking and
  sends visitor IPs to that provider. The one self-hosted file in
  `app/assets/fonts`, declared in `base/_fonts.scss`, is the home page's serif
- Semantic class names (`.table__primary`, `.btn--ghost`), never utility soup
- **No Tailwind, ever**

The visual direction is OpenAI's: Done is dressed the way ChatGPT is. A white
page, near-black ink, neutral greys, and **no accent colour** — `--accent` is
the ink itself, black on the white page and white on the dark one, for the
tick, the send button and focus. Headings are the same sans as everything
else, set medium and tight in sentence case; **nothing is set in capitals**.
Labels and facts are small and grey. Shapes are round and come from the radius
tokens (`--radius-sm`, `--radius`, `--radius-lg`, `--radius-pill`), never a
one-off value. Buttons are pills: a hairline on white, a step greyer on hover.
The primary is solid ink, and `.btn--send`, in the composer, is a solid circle
with an arrow and no words. The twelve palette colours
(`--sun` to `--sand`) exist so twelve projects can each wear one, as a dot or
a chart block — never as a button's fill. They, the status colours and the
gold of a lit priority star (`--star`) are the only colour on the page. A task
is a row on its own grey card (`--paper-card`), with no rule between rows. The
app is one centred column
(`--width-wide`); the narrow containers are for reading pages and small forms
only.

**The public home page is the one exception to all of the above.** It is
one line in a drawn crowd, on its own pale paper with its own serif and its
own blue accent, so it can sit beside answer.cloud — in `pages/_marketing.scss`, scoped to the
`.marketing` body class and prefixed `mk-`. Do not let any of it leak into the
signed-in app, and do not take it as licence for a second look anywhere else.

**No gradients, no decorative shadows.** The one shadow is `--shadow-float`,
and it is for a layer that floats over the page — a menu, a modal, a toast,
the editor's popovers — to separate it from what is underneath. A box that
sits in the flow never gets one. Focus is a darker edge and a grey ring; that
is a state, not decoration.

Dark mode is handled entirely by redefining tokens under
`prefers-color-scheme: dark`. Components should never need a dark-mode branch.

---

## 6. Stripe

**Billing belongs to the team, never to a user.** Subscriptions are **per seat**:
the Stripe quantity always equals the team's member count.

### Non-negotiables

1. **Verify the signature.** `Stripe::Webhook.construct_event`. Invalid ⇒ 400,
   and nothing else runs.
2. **Be idempotent.** Every event id is inserted into `stripe_events`, which has
   a unique index. A duplicate insert means a redelivery — return 200 and stop.
   Stripe guarantees at-least-once delivery; duplicates are normal, not errors.
3. **Do the work in a job.** The webhook controller records and enqueues. That
   is all it does.
4. **`Billing::ProcessStripeEvent` is the only writer of local subscription
   state.** Nothing else updates a `Subscription` from Stripe data.
5. **Never trust a redirect.** A successful return from Checkout means the
   browser came back, nothing more. The webhook is what makes a subscription
   real.
6. **Never call Stripe on the request path** to answer "is this team paid?".
   `Team#subscription_active?` reads local state.
7. **Pass an idempotency key** on every mutating Stripe call, so a retried job
   cannot double-charge.

### Handlers must be re-runnable

Set absolute state from the payload. Never increment, toggle, or apply a delta —
the job will be retried.

Price ids come from credentials via `Plan#stripe_price_id`, never from
`config/plans.yml` directly, so test and live ids can differ per environment.

---

## 7. Credentials and secrets

| Goes in | What |
|---|---|
| **Rails credentials** | Stripe keys and webhook secret, Stripe price ids, Sentry DSN, the production app host, Google OAuth client (optional), Anthropic API key (optional), Apple push key (optional) |
| **Environment variables** | `DATABASE_URL`, `REDIS_URL`, ports, thread counts, AWS region and bucket |
| **Nowhere** | AWS access keys |

```bash
bin/rails credentials:edit --environment development
bin/rails credentials:edit --environment production
```

- Never commit a `.key` file. They are gitignored; keep it that way
- Never put a secret in `.env.example`, a spec, a seed, or a comment
- Read with `Rails.application.credentials.dig(:stripe, :secret_key)`

### AWS uses IAM instance roles

SES and S3 resolve credentials from the **EC2 instance role**. There are no
access keys in this repository and none should ever be added — not to
`config/storage.yml`, not to credentials, not to the environment.

---

## 8. Background jobs

Active Job on Sidekiq. Queues: `critical`, `default`, `mailers`, `low`.

**Every job must be safe to run more than once.** Retries are expected, so a job
reads its target state from the database and reconciles, rather than applying a
change blindly. `Billing::SyncSeats` is the model to copy: it compares the
member count to the stored quantity and no-ops when they match.

All mail is `deliver_later`. Nothing in a request waits on SES.

---

## 9. Testing

RSpec, Capybara, FactoryBot, shoulda-matchers, WebMock. Outbound HTTP is blocked,
so a spec that accidentally reaches Stripe fails loudly.

```
spec/models      validations and invariants
spec/policies    every policy, every role, permitted AND forbidden
spec/requests    controllers end to end, including isolation
spec/services    multi-step behaviour, including idempotency
spec/system      user-facing flows
```

Expectations for new work:

- A new tenant-owned resource gets the isolation shared example. Not optional
- A new policy gets a spec **per role**, asserting both the allowed and the
  denied case. A policy spec that only proves the happy path proves nothing
- A new service that touches Stripe gets an idempotency spec — call it twice,
  assert one effect
- Webhook specs sign payloads with Stripe's real algorithm
  (`spec/support/stripe_helpers.rb`). Never stub signature verification away;
  a stub would keep passing if the check were deleted

---

## 10. Quality gates

```bash
bin/lint          # RuboCop, Brakeman, bundler-audit
bin/lint --fix    # autocorrect first
bin/ci            # everything CI runs
```

`.rubocop.yml` is the source of truth — editor plugins only mirror it. Its base
is `rubocop-rails-omakase`, and every deviation carries a comment saying why.

**Never silence a security warning without a written reason.** Do not add a
Brakeman ignore, a `rubocop:disable`, or a bundler-audit ignore without a comment
on the same line or directly above explaining the specific reason it is safe.
Prefer fixing the code.

---

## 11. Deployment

Hatchbox on AWS EC2. Puma, PostgreSQL, Redis, Sidekiq, SES, S3.

**No Docker. No Kamal. No Compose.** Do not add a `Dockerfile`, and do not
suggest containerising as a solution to anything.

Production needs `RAILS_MASTER_KEY` supplied externally and nothing else secret.
Everything else is in the environment variable table in `README.md` — if you add
a required variable, add it there and to `.env.example` in the same change.

---

## Quick reference — hard NOs

| Do not | Instead |
|---|---|
| `Model.find(params[:id])` on tenant data | `current_team.things.find(...)` |
| A `default_scope` for tenancy | Explicit scoping in the controller |
| A role check in a controller or view | A Pundit policy method |
| `record.team == Current.team` in a policy | Fix the controller's query |
| Trusting a Stripe redirect | Wait for the webhook |
| Calling Stripe to check entitlement | `team.subscription_active?` |
| An AWS access key anywhere | The EC2 instance IAM role |
| Tailwind, utility classes | The SASS design system and its tokens |
| React, Vue, a SPA | Turbo Frames and Streams |
| Docker, Kamal | Hatchbox |
| An admin framework | Plain Rails under `Admin::` |
| Silencing a scanner | Fixing the code, or a written reason |
| A gem for something small | Write the twenty lines |
