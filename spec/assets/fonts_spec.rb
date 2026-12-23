# frozen_string_literal: true

require "rails_helper"

# The app is set in the reader's own system sans and downloads no font. The
# public home page has one self-hosted serif. Both are easy to break silently:
# a renamed file or a missed rebuild fails at runtime, and a webfont creeping
# back into the app's tokens costs every page a download nobody asked for.
RSpec.describe "Fonts" do
  let(:font_dir) { Rails.root.join("app/assets/fonts") }
  let(:compiled_css) { Rails.root.join("app/assets/builds/application.css") }

  it "ships the home page's Source Serif 4 file" do
    expect(font_dir.glob("source-serif-4-*.woff2")).not_to be_empty
  end

  it "resolves every font referenced by the compiled stylesheet" do
    skip "run `npm run build:css` first" unless compiled_css.exist?

    referenced = compiled_css.read.scan(/url\(["']?([^"')]+\.woff2)["']?\)/).flatten.uniq
    expect(referenced).not_to be_empty

    missing = referenced.reject { |name| font_dir.join(File.basename(name)).exist? }
    expect(missing).to be_empty,
      "The stylesheet references fonts that are not in app/assets/fonts: #{missing.join(', ')}"
  end

  it "serves each font through Propshaft, fingerprinted" do
    font_dir.glob("*.woff2").each do |font|
      resolved = Rails.application.assets.load_path.find(font.basename.to_s)

      expect(resolved).to be_present, "Propshaft cannot resolve #{font.basename}"
      expect(resolved.digested_path.to_s).to match(/-[0-9a-f]{8,}\.woff2\z/)
    end
  end

  it "fetches no font from a third-party host" do
    # A CDN font request is render-blocking and hands visitor IPs to the
    # provider. Everything must be served by this application.
    #
    # Only real references count — the comments in base/_fonts.scss name
    # fonts.gstatic.com to explain where the files came from.
    cdn_hosts = /fonts\.(?:googleapis|gstatic)\.com|use\.typekit\.net|cdn\.jsdelivr\.net/

    sources = Rails.root.glob("app/assets/stylesheets/**/*.scss") +
              Rails.root.glob("app/views/layouts/*.erb")

    offenders = sources.select do |file|
      references = file.read.scan(/url\(([^)]*)\)|href=["']([^"']*)["']/).flatten.compact
      references.any? { |reference| reference.match?(cdn_hosts) }
    end

    expect(offenders).to be_empty,
      "These files fetch a font from a third-party host: #{offenders.join(', ')}"
  end

  it "sets the app in the system sans, with no webfont" do
    skip "run `npm run build:css` first" unless compiled_css.exist?

    # The first declaration of each token is :root's — the app's own.
    css = compiled_css.read

    expect(css[/--font-body:\s*([^;]+);/, 1]).to start_with("ui-sans-serif")
    expect(css[/--font-display:\s*([^;]+);/, 1]).to start_with("ui-sans-serif")
  end

  it "preloads no font in the app's own layouts" do
    %w[application admin].each do |layout|
      expect(Rails.root.join("app/views/layouts/#{layout}.html.erb").read).not_to include("preload_link_tag")
    end
  end
end
