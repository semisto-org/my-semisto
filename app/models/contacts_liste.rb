require "csv"

# v2 (C1) : la LISTE de la lentille Contacts, telle que l'écran v1
# `Contacto::ContactsController#index` (concern `ContactsManageable`) la montre
# à la même personne, dans le hub courant.
#
# Les règles sont celles de la v1, prises au même endroit :
#   · la famille regardée, personnes par défaut (`type=organisation` pour l'autre) ;
#     une recherche compte aussi ce qu'elle trouve dans l'autre famille ;
#   · la recherche dans tous les champs (`Contact.recherche_complete`, la même
#     qu'Academy) ;
#   · le filtre par étiquette, et le filtre « Accès My Semisto » (personnes
#     seulement) : `ContactsListe.filtrer_acces`, que la v1 appelle aussi ;
#   · deux tris seulement, Nom et Mise à jour (`ContactsListe.ordre`, idem) ;
#   · 60 par page.
# La cellule « Accès » ne dit l'état d'adhésion qu'aux admins du hub, comme le
# partiel v1 `contacts/_portal_toggle` (les autres y voient un tiret).
#
# L'export CSV reprend LE MÊME filtre, sans pagination, et les MÊMES colonnes
# (la cellule « Contact » s'y lit en deux colonnes, e-mail et téléphone, que
# la fiche montre à la même personne).
class ContactsListe
  PAR_PAGE = 60
  TRIS = {
    "name" => "LOWER(COALESCE(NULLIF(contacts.organisation_name, ''), contacts.last_name, contacts.first_name, contacts.email))",
    "updated" => "contacts.updated_at"
  }.freeze
  TRI_DEFAUT = "updated".freeze
  ACCES = %w[on off].freeze
  ACCES_CSV = { "membre" => "Membre ASBL", "promouvoir" => "Non membre", "sans_email" => "Pas d'e-mail" }.freeze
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
  def self.filtrer_acces(scope, valeur)
    enabled        = Member.where(id: MemberEnrollment.select(:member_id))
    enabled_ids    = enabled.select(:id).to_sql
    enabled_emails = enabled.select(:email).to_sql # members.email est normalisé (downcase)
    case valeur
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
  def self.ordre(tri, sens)
    if TRIS.key?(tri)
      Arel.sql("#{TRIS[tri]} #{sens == "desc" ? "DESC" : "ASC"} NULLS LAST")
    else
      Arel.sql("#{TRIS[TRI_DEFAUT]} DESC NULLS LAST")
    end
  end

  attr_reader :hub, :user, :type, :q, :tag_id, :acces, :tri, :sens

  def initialize(hub:, user:, params:)
    @hub = hub
    @user = user
    @type = Contact::KINDS.include?(params[:type]) ? params[:type] : "person"
    @q = params[:q].to_s.strip
    @tag_id = params[:tag_id].to_s[/\A\d+\z/]&.to_i
    @acces = ACCES.include?(params[:access]) && @type == "person" ? params[:access] : nil
    @tri = TRIS.key?(params[:sort]) ? params[:sort] : nil
    @sens = @tri ? (params[:direction] == "desc" ? "desc" : "asc") : "desc"
    @page_demandee = params[:page].to_i
  end

  def admin? = @admin ||= hub.memberships.exists?(user_id: user.id, role: "admin")

  def as_json(*)
    total = filtre.count
    pages = [ (total.to_f / PAR_PAGE).ceil, 1 ].max
    page = @page_demandee.clamp(1, pages)
    contacts = filtre.includes({ member: :user }, :tags, :linked_organisations, logo_attachment: :blob)
                     .order(self.class.ordre(tri, sens)).limit(PAR_PAGE).offset((page - 1) * PAR_PAGE).to_a
    {
      type: type,
      filtres: { q: q, tag_id: tag_id, acces: acces, tri: tri || TRI_DEFAUT, sens: sens },
      etiquettes: hub.tags.order(:name).map { |t| { id: t.id, nom: t.name } },
      total: total, page: page, pages: pages, par_page: PAR_PAGE, export_max: self.class.export_max,
      autre_famille: (q.present? ? cherche.where.not(kind: type).count : nil),
      admin: admin?,
      liens: {
        nouveau: type == "organisation" ? "/app/contacts/new?kind=organisation" : "/app/contacts/new",
        doublons: "/app/contacts/duplicates",
        fusion: "/app/contacts/merge"
      },
      lignes: lignes(contacts)
    }
  end

  def exportable? = filtre.count <= self.class.export_max

  # Toutes les lignes du filtre, dans l'ordre de l'écran ; séparateur « ; » et
  # BOM UTF-8, comme les autres exports (Excel et Numbers en français). Une
  # cellule qui commencerait par = + - @ est neutralisée (injection de formule).
  def to_csv
    contacts = filtre.includes({ member: :user }, :tags, :linked_organisations).order(self.class.ordre(tri, sens)).to_a
    lignes = lignes(contacts)
    entetes = [ "Nom", "E-mail", "Téléphone" ]
    entetes << "Organisations" if type == "person"
    entetes << "Site web" if type == "organisation"
    entetes << "Étiquettes"
    entetes += [ "Accès My Semisto", "Dernière connexion" ] if type == "person"
    entetes << "Mise à jour"
    par_id = contacts.index_by(&:id)
    "\uFEFF" + CSV.generate(col_sep: ";") do |csv|
      csv << entetes
      lignes.each do |l|
        c = par_id.fetch(l[:id])
        rangee = [ l[:nom], c.email, c.phone ]
        rangee << l[:organisations].join(", ") if type == "person"
        rangee << l[:site] if type == "organisation"
        rangee << l[:etiquettes].join(", ")
        rangee += [ ACCES_CSV[l[:acces]], l[:derniere_visite] && I18n.l(Time.zone.parse(l[:derniere_visite]), format: "%d/%m/%Y") ] if type == "person"
        rangee << I18n.l(c.updated_at, format: "%d/%m/%Y")
        csv << rangee.map { |v| sans_formule(v) }
      end
    end
  end

  def nom_fichier = "contacts-#{type == "organisation" ? "organisations" : "personnes"}-#{Date.current.iso8601}.csv"

  private

  def cherche
    @cherche ||= q.present? ? hub.contacts.recherche_complete(q) : hub.contacts
  end

  def filtre
    @filtre ||= begin
      scope = cherche.where(kind: type)
      scope = scope.where(id: ContactTag.where(tag_id: tag_id).select(:contact_id)) if tag_id
      scope = self.class.filtrer_acces(scope, acces) if acces
      scope
    end
  end

  def lignes(contacts)
    personnes = type == "organisation" ? ContactLink.where(organisation_contact_id: contacts.map(&:id)).group(:organisation_contact_id).count : {}
    par_email = membres_par_email(contacts)
    membres = contacts.map { |c| membre_effectif(c, par_email) }.compact
    asbl = MemberEnrollment.where(member_id: membres.map(&:id)).distinct.pluck(:member_id).to_set
    contacts.map do |c|
      membre = membre_effectif(c, par_email)
      vu = membre && [ membre.last_seen_at, membre.user&.last_seen_at ].compact.max
      {
        id: c.id,
        nom: c.display_name,
        initiales: initiales(c),
        organisation: c.organisation?,
        ligne: c.email.presence || c.phone.presence,
        url: "/app/contacts/#{c.id}",
        organisations: c.person? ? c.linked_organisations.map(&:display_name) : [],
        etiquettes: c.tags.map(&:name).sort,
        # An organisation: its logo, its website, its town, how many people are linked to it.
        logo_url: OrganisationLogo.url(c),
        site: c.organisation? ? UrlWeb.sure(c.website_url) : nil,
        ville: c.organisation? ? c.city.presence : nil,
        personnes: c.organisation? ? personnes.fetch(c.id, 0) : nil,
        acces: acces_de(c, membre, asbl),
        derniere_visite: vu&.iso8601,
        jamais_venu: c.person? && vu.nil? && membre.present? && (membre.user.present? || asbl.include?(membre.id) || membre.portal_reachable?),
        mis_a_jour: c.updated_at.iso8601
      }
    end
  end

  # `contacts/_portal_toggle` : admins du hub, personnes seulement.
  def acces_de(contact, membre, asbl)
    return nil unless admin? && contact.person?
    return "sans_email" if contact.email.blank?

    membre && asbl.include?(membre.id) ? "membre" : "promouvoir"
  end

  # `ContactsManageable#resolve_members_by_email` : un seul lot, adresses
  # secondaires comprises.
  def membres_par_email(contacts)
    emails = contacts.select { |c| c.member_id.nil? && c.email.present? }.map { |c| c.email.downcase }.uniq
    return {} if emails.empty?

    index = Member.index_by_any_email(emails)
    ActiveRecord::Associations::Preloader.new(records: index.values.compact, associations: :user).call
    index
  end

  def membre_effectif(contact, par_email)
    contact.member || (contact.email.present? ? par_email[contact.email.downcase] : nil)
  end

  # `ContactsHelper#contact_initials`.
  def initiales(contact)
    parts = contact.display_name.to_s.split(/[\s.@]+/).reject(&:blank?)
    (parts.first(2).map { |p| p[0] }.join.presence || "?").upcase
  end

  # L'injection de formule, écrite une fois (`CelluleCsv`).
  def sans_formule(valeur) = CelluleCsv.sans_formule(valeur)
end
