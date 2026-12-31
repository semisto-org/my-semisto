require "csv"

# v2 (C1) : la LISTE de la lentille Contacts, telle que l'écran v1
# `Contacto::ContactsController#index` (concern `ContactsManageable`) la montre
# à la même personne, dans le hub courant.
#
# Les règles sont celles de la v1, prises au même endroit :
#   · la famille regardée, personnes par défaut (`type=organisation` pour l'autre) ;
#     une recherche compte aussi ce qu'elle trouve dans l'autre famille ;
#   · la recherche dans tous les champs (`Contact.complete_search`, la même
#     qu'Academy) ;
#   · le filtre par étiquette, et le filtre « Accès My Semisto » (personnes
#     seulement) : `ContactsList.filter_access`, que la v1 appelle aussi ;
#   · deux tris seulement, Nom et Mise à jour (`ContactsList.ordre`, idem) ;
#   · 60 par page.
# La cellule « Accès » ne dit l'état d'adhésion qu'aux admins du hub, comme le
# partiel v1 `contacts/_portal_toggle` (les autres y voient un tiret).
#
# L'export CSV reprend LE MÊME filtre, sans pagination, et les MÊMES colonnes
# (la cellule « Contact » s'y lit en deux colonnes, e-mail et téléphone, que
# la fiche montre à la même personne).
class ContactsList
  PER_PAGE = 60
  SORTS = {
    "name" => "LOWER(COALESCE(NULLIF(contacts.organisation_name, ''), contacts.last_name, contacts.first_name, contacts.email))",
    "updated" => "contacts.updated_at"
  }.freeze
  DEFAULT_SORT = "updated".freeze
  ACCESS = %w[on off].freeze
  ACCESS_CSV = { "membre" => "Membre ASBL", "promouvoir" => "Non membre", "sans_email" => "Pas d'e-mail" }.freeze
  # Un export se construit en mémoire, en une requête : au-delà, on affine le filtre.
  EXPORT_MAX = 10_000
  class << self
    # Réglable par un test, qui ne crée pas 10 001 contacts.
    attr_writer :export_max

    def export_max = @export_max || EXPORT_MAX
  end

  # Le magasin du `rate_limit` de l'export : le cache de l'app (Solid Cache en
  # production), qu'un test remplace par une mémoire (le cache de test est un
  # null_store), comme `VatLookup::Cadence`.
  module Cadence
    class << self
      attr_accessor :backend

      def increment(...) = (backend || Rails.cache).increment(...)
    end
  end

  # Filtre « membre ASBL » de la v1 (P6) : le Member EFFECTIF, relié ou résolu
  # par e-mail. `on` = membre, `off` = tout le reste. Sous-requêtes sur members
  # (portée globale), le scope reste celui du hub.
  def self.filter_access(scope, value)
    enabled        = Member.where(id: MemberEnrollment.select(:member_id))
    enabled_ids    = enabled.select(:id).to_sql
    enabled_emails = enabled.select(:email).to_sql # members.email est normalisé (downcase)
    case value
    when "on"
      scope.where("contacts.member_id IN (#{enabled_ids}) OR LOWER(contacts.email) IN (#{enabled_emails})")
    when "off"
      scope.where(
        "(contacts.member_id IS NULL OR contacts.member_id NOT IN (#{enabled_ids})) " \
        "AND (contacts.email IS NULL OR LOWER(contacts.email) NOT IN (#{enabled_emails}))"
      )
    else scope
    end
  end

  # Le tri de la v1 : sans paramètre, Mise à jour décroissante. NULLS LAST pour
  # ne pas remonter les vides.
  def self.order(sort, direction)
    if SORTS.key?(sort)
      Arel.sql("#{SORTS[sort]} #{direction == "desc" ? "DESC" : "ASC"} NULLS LAST")
    else
      Arel.sql("#{SORTS[DEFAULT_SORT]} DESC NULLS LAST")
    end
  end

  attr_reader :hub, :user, :type, :q, :tag_id, :access, :sort_order, :direction

  def initialize(hub:, user:, params:)
    @hub = hub
    @user = user
    @type = Contact::KINDS.include?(params[:type]) ? params[:type] : "person"
    @q = params[:q].to_s.strip
    @tag_id = params[:tag_id].to_s[/\A\d+\z/]&.to_i
    @access = ACCESS.include?(params[:access]) && @type == "person" ? params[:access] : nil
    @sort_order = SORTS.key?(params[:sort]) ? params[:sort] : nil
    @direction = @sort_order ? (params[:direction] == "desc" ? "desc" : "asc") : "desc"
    @requested_page = params[:page].to_i
  end

  def admin? = @admin ||= hub.memberships.exists?(user_id: user.id, role: "admin")

  def as_json(*)
    total = filter.count
    pages = [ (total.to_f / PER_PAGE).ceil, 1 ].max
    page = @requested_page.clamp(1, pages)
    contacts = filter.includes({ member: :user }, :tags, :linked_organisations, logo_attachment: :blob)
                     .order(self.class.order(sort_order, direction)).limit(PER_PAGE).offset((page - 1) * PER_PAGE).to_a
    {
      type: type,
      filters: { q: q, tag_id: tag_id, access: access, sort_order: sort_order || DEFAULT_SORT, direction: direction },
      labels: hub.tags.order(:name).map { |t| { id: t.id, name: t.name } },
      total: total, page: page, pages: pages, per_page: PER_PAGE, export_max: self.class.export_max,
      other_family: (q.present? ? searched.where.not(kind: type).count : nil),
      admin: admin?,
      links: {
        new_item: type == "organisation" ? "/app/contacts/new?kind=organisation" : "/app/contacts/new",
        duplicates: "/app/contacts/duplicates",
        merging: "/app/contacts/merge"
      },
      rows: rows(contacts)
    }
  end

  def exportable? = filter.count <= self.class.export_max

  # Toutes les lignes du filtre, dans l'ordre de l'écran ; séparateur « ; » et
  # BOM UTF-8, comme les autres exports (Excel et Numbers en français). Une
  # cellule qui commencerait par = + - @ est neutralisée (injection de formule).
  def to_csv
    contacts = filter.includes({ member: :user }, :tags, :linked_organisations).order(self.class.order(sort_order, direction)).to_a
    rows = rows(contacts)
    headers = [ "Nom", "E-mail", "Téléphone" ]
    headers << "Organisations" if type == "person"
    headers << "Site web" if type == "organisation"
    headers << "Étiquettes"
    headers += [ "Accès My Semisto", "Dernière connexion" ] if type == "person"
    headers << "Mise à jour"
    by_id = contacts.index_by(&:id)
    "\uFEFF" + CSV.generate(col_sep: ";") do |csv|
      csv << headers
      rows.each do |l|
        c = by_id.fetch(l[:id])
        row = [ l[:name], c.email, c.phone ]
        row << l[:organisations].join(", ") if type == "person"
        row << l[:site] if type == "organisation"
        row << l[:labels].join(", ")
        row += [ ACCESS_CSV[l[:access]], l[:last_visit] && I18n.l(Time.zone.parse(l[:last_visit]), format: "%d/%m/%Y") ] if type == "person"
        row << I18n.l(c.updated_at, format: "%d/%m/%Y")
        csv << row.map { |v| without_formula(v) }
      end
    end
  end

  def file_name = "contacts-#{type == "organisation" ? "organisations" : "personnes"}-#{Date.current.iso8601}.csv"

  private

  def searched
    @searched ||= q.present? ? hub.contacts.complete_search(q) : hub.contacts
  end

  def filter
    @filter ||= begin
      scope = searched.where(kind: type)
      scope = scope.where(id: ContactTag.where(tag_id: tag_id).select(:contact_id)) if tag_id
      scope = self.class.filter_access(scope, access) if access
      scope
    end
  end

  def rows(contacts)
    people = type == "organisation" ? ContactLink.where(organisation_contact_id: contacts.map(&:id)).group(:organisation_contact_id).count : {}
    by_email = members_by_email(contacts)
    members = contacts.map { |c| full_member(c, by_email) }.compact
    asbl = MemberEnrollment.where(member_id: members.map(&:id)).distinct.pluck(:member_id).to_set
    contacts.map do |c|
      member = full_member(c, by_email)
      seen = member && [ member.last_seen_at, member.user&.last_seen_at ].compact.max
      {
        id: c.id,
        name: c.display_name,
        initials: initials(c),
        organisation: c.organisation?,
        row: c.email.presence || c.phone.presence,
        url: "/app/contacts/#{c.id}",
        organisations: c.person? ? c.linked_organisations.map(&:display_name) : [],
        labels: c.tags.map(&:name).sort,
        # An organisation: its logo, its website, its town, how many people are linked to it.
        logo_url: OrganisationLogo.url(c),
        site: c.organisation? ? UrlWeb.sure(c.website_url) : nil,
        city: c.organisation? ? c.city.presence : nil,
        people: c.organisation? ? people.fetch(c.id, 0) : nil,
        access: access_of(c, member, asbl),
        last_visit: seen&.iso8601,
        never_came: c.person? && seen.nil? && member.present? && (member.user.present? || asbl.include?(member.id) || member.portal_reachable?),
        updated: c.updated_at.iso8601
      }
    end
  end

  # `contacts/_portal_toggle` : admins du hub, personnes seulement.
  def access_of(contact, member, asbl)
    return nil unless admin? && contact.person?
    return "sans_email" if contact.email.blank?

    member && asbl.include?(member.id) ? "membre" : "promouvoir"
  end

  # `ContactsManageable#resolve_members_by_email` : un seul lot, adresses
  # secondaires comprises.
  def members_by_email(contacts)
    emails = contacts.select { |c| c.member_id.nil? && c.email.present? }.map { |c| c.email.downcase }.uniq
    return {} if emails.empty?

    index = Member.index_by_any_email(emails)
    ActiveRecord::Associations::Preloader.new(records: index.values.compact, associations: :user).call
    index
  end

  def full_member(contact, by_email)
    contact.member || (contact.email.present? ? by_email[contact.email.downcase] : nil)
  end

  # `ContactsHelper#contact_initials`.
  def initials(contact)
    parts = contact.display_name.to_s.split(/[\s.@]+/).reject(&:blank?)
    (parts.first(2).map { |p| p[0] }.join.presence || "?").upcase
  end

  # L'injection de formule, écrite une fois (`CellCsv`).
  def without_formula(value) = CellCsv.without_formula(value)
end
