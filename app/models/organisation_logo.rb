# The logo of an organisation in the CRM (Michael, 2026-12-30: « J'aimerais aussi
# avoir les logos des organisations »).
#
# It comes from the organisation's own website (`Finder`), or from a picture
# someone sends. `contacts.logo_source` says which:
#   · "website": found on its site, replaced by the next search ;
#   · "manual": chosen by someone, no automatic search ever touches it ;
#   · "none": removed by someone, no automatic search puts one back.
# Asking for a search on the card is a choice too: it lifts both locks.
#
# The search goes to the organisation's site only, never to a logo service: the
# list of the hub's contacts is nobody else's business. Every request passes
# through `LinkPreview::Fetcher`, which refuses private addresses.
module OrganisationLogo
  SOURCES = %w[website manual none].freeze

  class Unreadable < StandardError; end

  # Mailboxes that say nothing about the organisation behind them.
  GENERIC_DOMAINS = %w[
    gmail.com googlemail.com hotmail.com hotmail.be hotmail.fr outlook.com outlook.be outlook.fr live.com live.be live.fr msn.com
    yahoo.com yahoo.fr yahoo.be ymail.com icloud.com me.com mac.com aol.com gmx.com gmx.net gmx.fr mail.com protonmail.com proton.me pm.me
    skynet.be belgacom.net proximus.be telenet.be scarlet.be voo.be brutele.be orange.fr wanadoo.fr free.fr laposte.net sfr.fr
    tutanota.com tuta.io zoho.com mailo.com posteo.net posteo.de riseup.net disroot.org infomaniak.com ik.me etik.com
  ].freeze

  class << self
    # `LinkPreview.fetcher` is only set by the tests; production has none.
    def fetcher = LinkPreview.fetcher || LinkPreview::Fetcher.new

    # Where to look: the website, else the domain of the organisation's e-mail.
    def site_for(contact)
      return unless contact.organisation?
      return contact.website_url if contact.website_url.present?

      domain = contact.email.to_s.split("@", 2).last.to_s.strip.downcase
      "https://#{domain}" if domain.match?(/\A[a-z0-9.-]+\.[a-z]{2,}\z/) && GENERIC_DOMAINS.exclude?(domain)
    end

    def locked?(contact) = contact.logo_source.in?(%w[manual none])

    # Looks on the site, and keeps what it finds. True when a logo was found.
    # A site that does not answer leaves the current logo in place.
    def search!(contact)
      site = site_for(contact)
      before = choice(contact)
      bytes = site && Finder.new.call(site)
      found = bytes.present? && store!(contact, bytes, source: "website", unless_chosen_since: before)
      contact.update_columns(logo_checked_at: Time.current)
      found
    end

    # A picture chosen by someone: cleaned like the others (margins, size).
    def choose!(contact, bytes) = store!(contact, Picture.new(bytes).to_png, source: "manual")

    def choose_from_url!(contact, url)
      reply = fetcher.get(url, accepted: ->(type) { Finder.picture?(type) }, max_bytes: Finder::MAX_PICTURE_BYTES)
      choose!(contact, reply.body)
    rescue LinkPreview::Fetcher::Refusal => e
      raise Unreadable, e.message
    end

    def remove!(contact, source: "none")
      Contact.no_touching { contact.logo.purge if contact.logo.attached? }
      contact.update_columns(logo_source: source)
    end

    # The address of the picture, stable, so that the browser keeps it.
    def url(contact)
      return unless contact.organisation? && contact.logo.attached?

      Rails.application.routes.url_helpers.rails_storage_proxy_path(contact.logo, only_path: true)
    end

    private

    def choice(contact) = [ contact.logo_source, contact.logo.attachment&.blob_id ]

    # `no_touching`: finding a logo is not news about the contact, the « Mise à
    # jour » order of the list must not move. A search can last half a minute: when
    # someone chose or removed the logo in the meantime, their choice stands (false).
    # The picture is analysed before it is attached: the job that would otherwise do
    # it later touches the contact, out of reach of `no_touching`.
    def store!(contact, png, source:, unless_chosen_since: nil)
      contact.with_lock do
        next false if unless_chosen_since && locked?(contact) && choice(contact) != unless_chosen_since

        Contact.no_touching do
          blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(png), filename: "logo.png", content_type: "image/png")
          blob.analyze
          contact.logo.attach(blob)
        end
        contact.update_columns(logo_source: source)
      end
    end
  end
end
