require "test_helper"
require "vips"

# The logo of an organisation (2026-12-30): found on its website, cleaned, kept,
# and never put over a choice someone made.
class OrganisationLogoTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @pages = {}
    @asked = []
    @before = LinkPreview.fetcher
    LinkPreview.fetcher = LinkPreview::Fetcher.new(
      resolveur: ->(_) { [ "93.184.216.34" ] },
      transport: lambda { |uri, _ip, _max|
        @asked << uri.to_s
        type, body = @pages[uri.to_s]
        type ? [ 200, { "content-type" => type }, body ] : [ 404, {}, "" ]
      }
    )
  end

  teardown { LinkPreview.fetcher = @before }

  test "without a fetcher set, as in production, the search uses the real one" do
    LinkPreview.fetcher = nil
    assert_kind_of LinkPreview::Fetcher, OrganisationLogo.fetcher
    # A private address: refused before anything leaves the machine.
    assert_nil OrganisationLogo::Finder.new.call("http://127.0.0.1")
    assert_raises(OrganisationLogo::Unreadable) { OrganisationLogo.choose_from_url!(organisation!, "http://127.0.0.1/logo.png") }
  end

  # A drawing of `width` × `height` in the middle of see-through margins.
  def png(width, height, colour: [ 40, 120, 60 ], margin: 0)
    Vips::Image.black(width, height, bands: 4).new_from_image([ *colour, 255 ])
               .embed(margin, margin, width + margin * 2, height + margin * 2).write_to_buffer(".png")
  end

  def two_tones(width, height, margin: 0, **)
    image = Vips::Image.new_from_buffer(png(width, height, margin: margin, **), "")
    image.draw_rect([ 200, 60, 40, 255 ], margin + 2, margin + 2, image.width / 3, image.height / 3, fill: true).write_to_buffer(".png")
  end

  def site!(html, url = "https://atelier.exemple.org") = @pages[url] = [ "text/html", html ]
  def organisation!(**attrs) = @hub.contacts.create!(kind: "organisation", organisation_name: "Atelier Exemple", **attrs)
  def size(contact) = Vips::Image.new_from_buffer(contact.logo.download, "").then { |i| [ i.width, i.height ] }

  test "typing the website of an organisation fetches the logo of its header, margins cut off" do
    site!('<header><a href="/"><img src="/img/logo.png" alt="Atelier"></a></header><img src="/img/logo-partner.png">')
    @pages["https://atelier.exemple.org/img/logo.png"] = [ "image/png", two_tones(200, 80, margin: 40) ]
    before = nil
    contact = perform_enqueued_jobs do
      organisation!(website_url: "atelier.exemple.org").tap { |c| before = c.updated_at }
    end

    contact.reload
    assert_equal "https://atelier.exemple.org", contact.website_url
    assert_equal "website", contact.logo_source
    assert_equal [ 200, 80 ], size(contact)
    assert_not_includes @asked, "https://atelier.exemple.org/img/logo-partner.png"
    assert_equal before.to_i, contact.updated_at.to_i, "un logo trouvé ne remonte pas la fiche dans la liste"
    assert_match %r{\A/rails/active_storage/blobs/proxy/}, OrganisationLogo.url(contact)
  end

  test "the declared logo first, the icon of the site for want of better, a tiny icon never" do
    finder = OrganisationLogo::Finder.new
    page = ->(html) { LinkPreview::Fetcher::AnswerItem.new(url: "https://atelier.exemple.org/fr/", content_type: "text/html", corps: html) }
    order = finder.candidates(page.call(<<~HTML)).map(&:url)
      <link rel="icon" sizes="32x32" href="/i32.png"><link rel="apple-touch-icon" href="/touch.png">
      <script type="application/ld+json">{"@graph":[{"@type":"Organization","logo":{"url":"https://cdn.exemple.org/declared.png"}}]}</script>
      <script type="application/ld+json">{broken</script>
      <footer><img src="/logo-footer.png" class="logo"></footer>
    HTML
    assert_equal %w[https://cdn.exemple.org/declared.png https://atelier.exemple.org/touch.png https://atelier.exemple.org/i32.png https://atelier.exemple.org/favicon.ico], order

    site!('<link rel="icon" href="/i32.png">')
    @pages["https://atelier.exemple.org/i32.png"] = [ "image/png", two_tones(32, 32) ]
    assert_nil finder.call("https://atelier.exemple.org")
  end

  test "a logo that is neither at the top nor a way home comes after the icon of the site ; a wall of clients never" do
    page = LinkPreview::Fetcher::AnswerItem.new(url: "https://atelier.exemple.org/", content_type: "text/html", corps: <<~HTML)
      <link rel="apple-touch-icon" href="/touch.png">
      <main><p><img src="/label-logo.png"></p><div class="logos"><img src="/autre-logo.png"></div></main>
    HTML
    assert_equal %w[touch.png label-logo.png favicon.ico], OrganisationLogo::Finder.new.candidates(page).map { |c| File.basename(c.url) }
  end

  test "an SVG is drawn, a white logo gets a dark background" do
    svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 40"><rect width="100" height="40" fill="#206040"/><circle cx="20" cy="20" r="9" fill="#fff"/></svg>'
    picture = OrganisationLogo::Picture.new(svg)
    assert_equal [ 640, 256 ], [ picture.width, picture.height ]

    white = OrganisationLogo::Picture.new(two_tones(120, 60, colour: [ 255, 255, 255 ]).then { |b| b })
    assert_not white.light?, "un aplat plein n'est pas un logo blanc"

    ring = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 40"><circle cx="20" cy="20" r="15" fill="#fff"/><rect x="50" y="10" width="45" height="20" fill="#fff"/></svg>'
    light = OrganisationLogo::Picture.new(ring)
    assert light.light?
    assert_equal OrganisationLogo::Picture::DARK, Vips::Image.new_from_buffer(light.to_png, "").getpoint(1, 1).first(3).map(&:to_i)
  end

  test "what is not a logo is refused" do
    [ "not a picture", png(8, 8), png(900, 20), "<svg>broken", Vips::Image.black(100, 100, bands: 4).write_to_buffer(".png") ].each do |bytes|
      assert_raises(OrganisationLogo::Unreadable) { OrganisationLogo::Picture.new(bytes) }
    end
  end

  test "without a website, the domain of its own e-mail is tried, never a public mailbox" do
    assert_equal "https://atelier.exemple.org", OrganisationLogo.site_for(Contact.new(kind: "organisation", email: "info@Atelier.exemple.org"))
    assert_nil OrganisationLogo.site_for(Contact.new(kind: "organisation", email: "atelier@gmail.com")) # garde-donnees: ok (a public mailbox, invented name)
    assert_nil OrganisationLogo.site_for(Contact.new(kind: "person", email: "info@atelier.exemple.org"))
    assert_no_enqueued_jobs(only: OrganisationLogoJob) { organisation!(email: "atelier@gmail.com") } # garde-donnees: ok (same)
    assert_enqueued_jobs(1, only: OrganisationLogoJob) { organisation!(email: "info@atelier.exemple.org") }
  end

  test "a chosen logo, or a removed one, is never replaced by the automatic search" do
    contact = organisation!
    OrganisationLogo.choose!(contact, two_tones(100, 100))
    assert_no_enqueued_jobs(only: OrganisationLogoJob) { contact.update!(website_url: "https://atelier.exemple.org") }
    OrganisationLogoJob.perform_now(contact)
    assert_empty @asked
    assert contact.reload.logo.attached?

    OrganisationLogo.remove!(contact)
    OrganisationLogoJob.perform_now(contact.reload)
    assert_empty @asked
    assert_not contact.reload.logo.attached?
  end

  test "a picture chosen while the search is still running is kept ; a search asked for again replaces it" do
    site!('<header><img class="logo" src="/l.png"></header>')
    @pages["https://atelier.exemple.org/l.png"] = [ "image/png", two_tones(100, 60) ]
    contact = organisation!(website_url: "https://atelier.exemple.org")
    chosen = two_tones(80, 80)
    slow = Object.new
    slow.define_singleton_method(:call) do |site|
      OrganisationLogo.choose!(Contact.find(contact.id), chosen)
      OrganisationLogo::Finder.allocate.tap { |f| f.send(:initialize) }.call(site)
    end
    real = OrganisationLogo::Finder.method(:new)
    OrganisationLogo::Finder.define_singleton_method(:new) { |*| slow }
    begin
      assert_not OrganisationLogo.search!(contact)
    ensure
      OrganisationLogo::Finder.define_singleton_method(:new, real)
    end
    assert_equal [ "manual", [ 80, 80 ] ], [ contact.reload.logo_source, size(contact) ]

    assert OrganisationLogo.search!(contact)
    assert_equal [ "website", [ 100, 60 ] ], [ contact.reload.logo_source, size(contact) ]
  end

  test "changing the website drops the logo found on the former one ; a silent site changes nothing" do
    site!('<img class="logo" src="/l.png">')
    @pages["https://atelier.exemple.org/l.png"] = [ "image/png", two_tones(100, 60) ]
    contact = perform_enqueued_jobs { organisation!(website_url: "https://atelier.exemple.org") }.reload
    assert contact.logo.attached?

    @pages.clear
    assert_not OrganisationLogo.search!(contact)
    assert contact.reload.logo.attached?

    perform_enqueued_jobs { contact.update!(website_url: "https://autre.exemple.org") }
    assert_not contact.reload.logo.attached?
  end

  test "a merge keeps the website and the logo of the absorbed card when the kept one has none" do
    kept = organisation!
    lost = @hub.contacts.create!(kind: "organisation", organisation_name: "Atelier Exemple ASBL", website_url: "https://atelier.exemple.org")
    OrganisationLogo.choose!(lost, two_tones(100, 60))
    kept.merge_into!(lost, actor: users(:one))

    kept = Contact.find(kept.id)
    assert_equal "https://atelier.exemple.org", kept.website_url
    assert_equal "manual", kept.logo_source
    assert_equal [ 100, 60 ], size(kept)
  end
end
