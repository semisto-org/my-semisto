class Contact < ApplicationRecord
  include Recordable # ISC-35 — Contact entre dans la spine Recording (commentaires, @mentions, activité)
  has_rich_text :notes

  # Issue #29 — levée quand une fusion (Merge people) est refusée (hub différent,
  # kind différent, ou fusion d'un contact sur lui-même).
  class MergeError < StandardError; end

  KINDS = %w[person organisation].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :member, optional: true # ISC-207 — lien CRM dérivé (jamais auto sans email explicite)
  validates :member_id, uniqueness: { scope: :hub_id }, allow_nil: true

  # Liens personne ↔ organisation (ContactLink, many-to-many, même hub).
  has_many :links_as_person, class_name: "ContactLink", foreign_key: :person_contact_id, dependent: :destroy
  has_many :linked_organisations, through: :links_as_person, source: :organisation
  has_many :links_as_organisation, class_name: "ContactLink", foreign_key: :organisation_contact_id, dependent: :destroy
  has_many :linked_people, through: :links_as_organisation, source: :person

  has_many :funded_subsidies, class_name: "Subsidy", foreign_key: :funder_id, dependent: :nullify, inverse_of: :funder # priorité 6
  has_many :contact_tags, dependent: :destroy
  # 2026-10-27 — ses factures de vente : la facture émise garde le client figé, le
  # brouillon perd seulement son lien.
  has_many :sales_invoices, dependent: :nullify
  # Semisto Experience — un formateur invité garde ses propositions : on ne supprime
  # pas son contact sous elles.
  has_one :experience_trainer, dependent: :restrict_with_error
  has_many :tags, through: :contact_tags
  has_many :other_emails, class_name: "ContactEmail", dependent: :destroy

  # The internal CRM (Michael, 2026-12-24): who follows the relationship, what
  # was said with the person, and the next things to do with them.
  belongs_to :referent, class_name: "User", optional: true
  has_many :interactions, class_name: "ContactInteraction", dependent: :destroy
  has_many :contact_tasks, dependent: :destroy
  has_many :contact_requests, dependent: :destroy
  has_one :nova_summary, class_name: "ContactNovaSummary", dependent: :delete
  has_many :contact_list_entries, dependent: :delete_all
  has_many :suggestions, class_name: "ContactSuggestion", dependent: :delete_all

  has_many :participants # Academy ; les Participant sont réassignés à la fusion (#29)

  # #1381 (ISC-1471) — ce qui INTERDIT la purge automatique d'un contact, même
  # forme que `Project#purgeable?` (#807). Un contact inscrit à une formation
  # porte l'historique d'inscription et de paiement de l'Academy : le détruire
  # exigerait de détruire ses `Participant`, et `participants.contact_id` n'a
  # volontairement ni `dependent:` ni `ON DELETE` — cet historique ne part
  # jamais en cascade. Un tel contact reste donc À LA CORBEILLE, restaurable,
  # et la corbeille du hub le DIT. Le détruire est une décision humaine.
  def purgeable? = participants.none?

  validates :kind, inclusion: { in: KINDS }
  # Durcissement : le profil LinkedIn est une adresse http(s), rien d'autre (cf. UrlWeb).
  include UrlWeb
  url_web :linkedin_url, :website_url

  # The logo of an organisation, found on its website or chosen (see `OrganisationLogo`).
  has_one_attached :logo
  after_commit :look_for_logo, on: %i[create update]

  # #1176 (ISC-1099) — LE NOM SE RANGE À L'ÉCRITURE, SANS JAMAIS FORCER LA CASSE.
  #
  # Au MODÈLE et non dans un formulaire : un contact naît par quatre portes
  # différentes (Contacto, inscription publique, import legacy, API polymorphe)
  # et une garde posée dans un contrôleur n'en couvrirait qu'une. Ce qui se
  # nettoie : les espaces de tête et de queue, les espaces internes multiples,
  # les espaces insécables collés depuis un PDF, et la chaîne vide qui redevient
  # `NULL` — une moitié absente doit être absente, pas vide, sinon
  # `display_name` recompose un espace orphelin.
  #
  # Ce qui NE se touche PAS : la casse. « van den Berg », « d'Hondt » et
  # « McCarthy » sont justes, et une règle mécanique appliquée à la saisie les
  # casserait sans qu'aucune passe ultérieure puisse les retrouver. Le recasage
  # est un geste séparé, celui de la passe de réparation
  # (`ContactNamesUniformisation`), qui se relit avant d'écrire.
  before_validation :normalize_names

  # #1176 (ISC-1103) — LE NOM CORRIGÉ SE PROPAGE, ET LA SPINE NE GARDE PAS L'ANCIEN.
  #
  # Le `Recording` du contact porte son nom affiché comme titre : sans cette
  # resynchronisation, la recherche, l'activité et la corbeille continueraient
  # d'afficher « GIRARDIN Arnaud » alors que la fiche dit « Arnaud Girardin ».
  # Posé en callback de modèle et non dans la tâche rake : une correction faite
  # à la main dans Contacto doit propager exactement comme la passe en masse.
  after_save :resynchronize_name, if: :saved_change_to_name?

  # #1016 — INVARIANT MODÈLE (et non garde de contrôleur, cf. mémoire « spine
  # invariants ») : on ne POSE pas sur un contact l'e-mail déjà porté par un AUTRE
  # contact du même hub. Volontairement conditionnelle au CHANGEMENT d'e-mail, et
  # non une unicité globale : des doublons historiques existent en base (fusions en
  # cours, imports legacy) et doivent rester enregistrables sur une édition qui ne
  # touche pas l'e-mail — sinon corriger un téléphone deviendrait impossible.
  # Comparaison insensible à la casse : « Jean@X.be » et « jean@x.be » sont la même
  # boîte, et les deux chemins de création (inscription manuelle, formulaire public)
  # retrouvent le contact existant de la même main.
  validate :email_free_in_hub, if: -> { email.present? && email_changed? }

  # Listing clients annuel (audit comptable, priorité 5) — le N° DE TVA se range
  # à l'écriture (`VatNumber` : « BE0790631657 ») et se contrôle quand il change :
  # un numéro historique mal formé reste enregistrable sur une édition qui ne le
  # touche pas, comme l'e-mail ci-dessus.
  before_validation { self.vat_number = VatNumber.normalize(vat_number) if vat_number_changed? }
  # 2026-10-27 — le pays de facturation en code ISO à deux lettres (« be » → « BE »).
  normalizes :country, with: ->(value) { value.to_s.strip.upcase }
  validate :vat_number_valid, if: -> { vat_number.present? && vat_number_changed? }

  scope :people, -> { where(kind: "person") }
  scope :organisations, -> { where(kind: "organisation") }

  # #893 — un contact de démonstration. C'est la SEULE chose que la démo crée qui
  # ne descende pas d'un projet : les participants d'une formation pointent vers
  # le CRM, qui survit à la suppression du projet. Un faux contact oublié là finit
  # dans une newsletter — le marqueur existe pour que le retrait puisse le trouver.
  scope :demos, -> { where(demo: true) }
  scope :outside_demo, -> { where(demo: false) }

  # Chaque contact possède un Recording (bucket = HQ de son hub), créé sur TOUS les
  # chemins de création. Best-effort : sans utilisateur attribuable, on n'en crée pas
  # (le backfill / un chemin authentifié ultérieur le rattrape).
  after_create :ensure_recording

  def person? = kind == "person"
  def organisation? = kind == "organisation"

  # Epic #355 (P2) — les contacts du hub PROMOUVABLES en membres : un email (requis
  # pour adhérer), et ce membre-là (par email→member ou lien CRM) n'a pas déjà
  # d'adhésion dans le hub. Partagé par l'écran Membres et l'API (parité 2026-10-05).
  def self.promotable_to_membership(hub)
    enrolled_member_ids = hub.member_enrollments.select(:member_id)
    already_linked = hub.contacts.where(member_id: enrolled_member_ids).select(:id)
    enrolled_emails = Member.where(id: enrolled_member_ids).pluck(:email) +
                      MemberEmail.confirmed.where(member_id: enrolled_member_ids).pluck(:email) # 2026-10-21

    scope = hub.contacts.where.not(email: [ nil, "" ]).where.not(id: already_linked)
    enrolled_emails.empty? ? scope : scope.where.not("LOWER(TRIM(contacts.email)) IN (?)", enrolled_emails)
  end

  # Epic #355 (P6, critère verrouillé Michael 2026-07-14) — promotion d'un contact
  # en membre ADHÉRENT de l'ASBL : Member par email + lien CRM + adhésion offerte
  # (0 €, jusqu'à la fin de l'année) + email de bienvenue optionnel. Chemin UNIQUE de
  # promotion, partagé par Administratio « Membres » (unitaire/masse, P2) et
  # l'action Contacto (ex-toggle portail, P6). Renvoie l'enrollment ; nil si pas
  # d'email ou déjà membre du hub (idempotent).
  # La fin de l'adhésion offerte à la promotion : le 31 décembre de l'année en
  # cours. Une date en dur (fin 2026) offrait, dès le 1er janvier 2027, une
  # adhésion d'un seul jour.
  # L'écran de promotion (v2) la lit ici pour la dire, sans date recopiée.
  def self.offered_membership_end(on = Date.current) = on.end_of_year

  def promote_to_member!(send_welcome: true)
    return nil if email.blank?

    member = Member.for_email!(email, name: civil_name) # #1176 (ISC-1103) — Member#name = nom civil
    return nil if member.member_enrollments.exists?(hub: hub)

    enrollment = transaction do
      update!(member: member) if member_id.nil?
      e = hub.member_enrollments.create!(member: member, membership_type: "adherent", joined_on: Date.current)
      e.membership_fees.create!(
        hub: hub, source: "offered_manual", status: "paid", paid_at: Time.current,
        starts_on: Date.current, ends_on: self.class.offered_membership_end, amount_cents: 0
      )
      e
    end
    MembershipMailer.welcome(enrollment).deliver_later if send_welcome
    enrollment
  end

  # ── 2026-10-27 (Michael) — LES STAGIAIRES DU DESIGN LABS ──────────────────
  #
  # « Pour des contacts spécifiques, je dois pouvoir cocher une case "Activer la
  # possibilité de marquer son intérêt pour un stage". » La case vit sur le
  # CONTACT (une décision du hub sur une personne précise) ; ce que la personne
  # en fait — disponible ou non — vit sur son MEMBRE, depuis son profil My
  # Semisto (`Member#internship_available`).
  #
  # Cocher la case relie le contact à son membre (retrouvé ou créé par l'e-mail,
  # comme `promote_to_member!`) : sans ce lien, la personne n'aurait pas de
  # profil où répondre. C'est un lien explicite, posé à la main — la même
  # nature que le portage d'un jardin, qui ouvre lui aussi le portail
  # (`Member#portal_reachable?`).
  scope :invited_to_intern, -> { where(internship_invited: true) }
  scope :available_interns, -> { invited_to_intern.joins(:member).where(members: { internship_available: true }) }

  # Michael, le 2026-10-27 : « Il faudrait pouvoir choisir de leur envoyer ou
  # non l'email. » Une seconde case, jamais retenue en base : cochée, elle envoie
  # l'invitation (`MySemistoMailer#internship_invitation`) une fois le contact
  # enregistré — ce qui permet aussi de la renvoyer plus tard.
  attribute :send_internship_invitation, :boolean, default: false
  after_commit :deliver_internship_invitation, if: -> { send_internship_invitation && internship_invited? && member && email.present? }

  validate :internship_invitation_reachable, if: -> { internship_invited? && will_save_change_to_internship_invited? }
  before_save :link_member_for_internship, if: -> { internship_invited? && member_id.nil? }

  # #1110 (ISC-1023) — LA PERSONNE EXTÉRIEURE, RETROUVÉE OU CRÉÉE.
  #
  # « Un Contact peut être créé depuis l'écran d'attribution, sans quitter la
  # page — sinon la fonction n'est utilisable qu'en préparant ses contacts à
  # l'avance, ce que personne ne fera. » On RETROUVE avant de créer, et par deux
  # clés : l'e-mail quand il y en a un (c'est la clé forte, et #1016 en a fait un
  # invariant de hub), le nom affiché sinon. Sans ça, chaque réunion où Coralie
  # parle ajouterait une Coralie au CRM, et #29 aurait du travail pour rien.
  #
  # L'e-mail est FACULTATIF : on connaît rarement l'adresse d'un invité de visio,
  # et l'unicité d'e-mail par hub ne se déclenche que sur un e-mail présent —
  # deux contacts sans adresse cohabitent donc sans se gêner.
  def self.find_or_create_person!(hub:, name:, email: nil)
    name = name.to_s.squish
    raise ArgumentError, "un contact a besoin d'un nom" if name.blank?

    email = email.to_s.strip.presence
    found = by_email(hub, email) || by_displayed_name(hub, name)
    return found if found

    first_name, family_name = name.split(" ", 2)
    hub.contacts.create!(kind: "person", first_name: first_name, last_name: family_name, email: email)
  end

  # Le nom affiché d'une PERSONNE, côté SQL : « prénom nom » recomposé comme
  # `display_name` le fait en Ruby (les vides sautent, pas seulement les NULL).
  DISPLAYED_NAME_SQL = "LOWER(BTRIM(CONCAT_WS(' ', NULLIF(BTRIM(first_name), ''), NULLIF(BTRIM(last_name), ''))))".freeze

  # #1174 — L'ORDRE DE CE QU'ON VOIT. Trier sur `last_name` une liste rendue en
  # « prénom nom » la rend illisible dès qu'une fiche porte ses deux champs à
  # l'envers — le cas de centaines de fiches importées, où l'on lit « GIRARDIN
  # Arnaud » juste avant « Christian Aubry » : la colonne triée n'est pas celle
  # affichée. Ce tri porte donc sur la chaîne RENDUE, recomposée exactement comme
  # `display_name` (organisation → raison sociale, personne → prénom+nom, repli
  # e-mail dans les deux cas). Il ne répare pas les fiches inversées ; il fait
  # juste que la liste dit la vérité sur son propre ordre.
  DISPLAY_ORDER_SQL = <<~SQL.squish.freeze
    LOWER(BTRIM(CASE WHEN contacts.kind = 'organisation'
      THEN COALESCE(NULLIF(BTRIM(contacts.organisation_name), ''), contacts.email)
      ELSE COALESCE(NULLIF(#{DISPLAYED_NAME_SQL}, ''), contacts.email) END))
  SQL
  # `tries_…` et non `by_displayed_name` : ce nom-là est déjà pris, quelques lignes
  # plus bas, par le FINDER privé qui retrouve un contact d'après son nom affiché.
  scope :sorted_by_poster_name, -> { order(Arel.sql(DISPLAY_ORDER_SQL)) }

  # #1174 — LA recherche d'un contact par ce qu'on en tape : prénom, nom, raison
  # sociale, e-mail. Une seule définition, partagée par tous les typeaheads (#390
  # finances, porteur du projet) : deux recherches divergentes, ce sont deux
  # listes différentes pour la même frappe.
  scope :search_query, ->(query) {
    reason = "%#{sanitize_sql_like(query.to_s.strip)}%"
    where("contacts.organisation_name ILIKE :p OR contacts.first_name ILIKE :p " \
          "OR contacts.last_name ILIKE :p OR contacts.email ILIKE :p " \
          "OR EXISTS (SELECT 1 FROM contact_emails ce WHERE ce.contact_id = contacts.id AND ce.email ILIKE :p)", p: reason)
  }

  # Retour terrain du 2026-10-06 (Michael, pour Mohammad) — « une recherche
  # efficace qui cherche dans tous les champs texte d'un contact ». Les champs de
  # la fiche (noms, e-mail, téléphone, région, LinkedIn), ses notes, ses
  # étiquettes et les organisations auxquelles une personne est liée. Insensible
  # aux accents comme aux majuscules. `search_query` (plus haut) reste la recherche
  # par NOM des typeaheads : là, une frappe ne doit pas remonter un contact parce
  # que le mot figure dans ses notes.
  FULL_SEARCH_SQL = <<~SQL.squish.freeze
    unaccent(COALESCE(contacts.first_name, '')) ILIKE unaccent(:p)
    OR unaccent(COALESCE(contacts.last_name, '')) ILIKE unaccent(:p)
    OR unaccent(concat_ws(' ', contacts.first_name, contacts.last_name)) ILIKE unaccent(:p)
    OR unaccent(concat_ws(' ', contacts.last_name, contacts.first_name)) ILIKE unaccent(:p)
    OR unaccent(COALESCE(contacts.organisation_name, '')) ILIKE unaccent(:p)
    OR unaccent(COALESCE(contacts.email, '')) ILIKE unaccent(:p)
    OR EXISTS (SELECT 1 FROM contact_emails ce WHERE ce.contact_id = contacts.id AND ce.email ILIKE :p)
    OR unaccent(COALESCE(contacts.phone, '')) ILIKE unaccent(:p)
    OR (:figures <> '' AND regexp_replace(COALESCE(contacts.phone, ''), '[^0-9]', '', 'g') LIKE :c)
    OR unaccent(COALESCE(contacts.region, '')) ILIKE unaccent(:p)
    OR unaccent(COALESCE(contacts.linkedin_url, '')) ILIKE unaccent(:p)
    OR unaccent(COALESCE(contacts.website_url, '')) ILIKE unaccent(:p)
    OR EXISTS (SELECT 1 FROM action_text_rich_texts rt
               WHERE rt.record_type = 'Contact' AND rt.record_id = contacts.id AND rt.name = 'notes'
                 AND unaccent(regexp_replace(COALESCE(rt.body, ''), '<[^>]*>', ' ', 'g')) ILIKE unaccent(:p))
    OR EXISTS (SELECT 1 FROM contact_tags ct JOIN tags t ON t.id = ct.tag_id
               WHERE ct.contact_id = contacts.id AND unaccent(t.name) ILIKE unaccent(:p))
    OR EXISTS (SELECT 1 FROM contact_links cl JOIN contacts o ON o.id = cl.organisation_contact_id
               WHERE cl.person_contact_id = contacts.id AND unaccent(COALESCE(o.organisation_name, '')) ILIKE unaccent(:p))
  SQL
  scope :complete_search, ->(query) {
    figures = phone_figures(query)
    where(FULL_SEARCH_SQL, p: "%#{sanitize_sql_like(query.to_s.strip)}%", figures: figures, c: "%#{figures}%")
  }

  # 2026-10-08 (Michael) — retrouver quelqu'un par son numéro, quelle que soit la
  # façon dont il a été saisi : « 0475/12.34.56 », « +32 475 12 34 56 » et
  # « 0475 123 456 » sont le même numéro. On compare les seuls chiffres, sans le
  # 0 national ni l'indicatif pays (quand la frappe commence par + ou 00), si
  # bien que la partie commune est toujours le numéro d'abonné. Une frappe qui
  # n'a pas l'allure d'un numéro (des lettres, moins de 4 chiffres) ne cherche
  # pas par chiffres : « Anne 2 » ne doit pas remonter tous les numéros en 2.
  COUNTRY_CALLING_CODES = /\A(?:352|32|33|31|49|41)/

  def self.phone_figures(query)
    text = query.to_s.strip
    return "" unless text.match?(%r{\A[\d\s+().\/-]+\z})

    figures = text.gsub(/\D/, "")
    return "" if figures.length < 4

    international = text.start_with?("+") || figures.start_with?("00")
    figures = figures.delete_prefix("00")
    figures = figures.sub(COUNTRY_CALLING_CODES, "") if international
    figures.sub(/\A0+/, "")
  end

  # L'annuaire d'Academy (2026-10-06) : les contacts que l'étiquette « academy »
  # range dans la lentille. Une étiquette, pas une colonne : le tri se fait avec
  # ce que le CRM a déjà (cf. principe Michael « ne pas surcharger le data model »).
  ACADEMY_TAG = "academy".freeze
  # 2026-10-28 (Michael) — l'étiquette qui range un contact du Réseau Academy
  # parmi les Formateur·rices, avant même qu'une session le nomme.
  FACILITATOR_TAG = "formateur·rice".freeze

  scope :labelled, ->(name) {
    where(id: ContactTag.joins(:tag).where("LOWER(tags.name) = ?", name.to_s.downcase).select(:contact_id))
  }

  # Les ANIMATEURS d'une formation sont des contacts (2026-10-07, Michael) : un
  # formateur extérieur n'a pas de compte Terranova. On propose l'annuaire
  # Academy — les personnes étiquetées « academy » — plus ceux déjà choisis, pour
  # ne jamais masquer un animateur posé avant qu'on l'étiquette.
  def self.offerable_facilitators(hub, already_chosen = [])
    hub.contacts.where(id: hub.contacts.people.labelled(ACADEMY_TAG).select(:id))
       .or(hub.contacts.where(id: Array(already_chosen)))
       .sorted_by_poster_name
  end

  # Le contact d'un utilisateur dans ce hub, retrouvé (lien membre, puis e-mail)
  # ou créé, et rangé dans l'annuaire Academy. Sert à convertir les animateurs
  # qui étaient des Users (migration 2026-10-07).
  def self.for_user!(hub, user)
    contact = (user.member_id && hub.contacts.find_by(member_id: user.member_id)) ||
              by_email(hub, user.email_address)
    contact ||= hub.contacts.create!(
      kind: "person", member_id: user.member_id, email: user.email_address,
      first_name: user.first_name, last_name: user.last_name
    )
    contact.file_in_academy!
    contact
  end

  def file_in_academy!
    tag = hub.tags.where("LOWER(name) = ?", ACADEMY_TAG).first || hub.tags.create!(name: ACADEMY_TAG)
    tags << tag unless tags.include?(tag)
  end

  # L'adresse principale de la fiche, ou l'une des autres (`ContactEmail`).
  scope :portant_address, ->(email) {
    address = email.to_s.strip.downcase
    where("LOWER(contacts.email) = ?", address).or(where(id: ContactEmail.where(email: address).select(:contact_id)))
  }

  # La personne du hub qui porte cette adresse — sur sa fiche, ou comme adresse
  # (principale ou secondaire) du membre lié. Chemin partagé des inscriptions.
  def self.person_by_email(hub, email) = by_email(hub, email.to_s.strip.presence)

  def self.by_email(hub, email)
    return nil if email.blank?

    hub.contacts.people.where("LOWER(contacts.email) = ?", email.downcase).first ||
      hub.contacts.people.portant_address(email).first ||
      by_member_address(hub, email)
  end
  private_class_method :by_email

  # 2026-10-21 — LA MÊME PERSONNE, PAR UNE AUTRE DE SES ADRESSES. Un designer
  # inscrit avec sa Gmail a déjà sa fiche au hub sous son adresse @semisto.org :
  # on retrouve la fiche par le membre qui porte les deux adresses (lien CRM,
  # ou adresse principale du membre sur la fiche), au lieu d'en créer une
  # seconde.
  def self.by_member_address(hub, email)
    member = Member.find_by_any_email(email)
    return nil unless member

    hub.contacts.people.find_by(member_id: member.id) ||
      hub.contacts.people.where("LOWER(contacts.email) IN (?)", member.all_emails).first
  end

  def self.by_displayed_name(hub, name)
    hub.contacts.people.where("#{DISPLAYED_NAME_SQL} = ?", name.downcase).first
  end
  private_class_method :by_displayed_name

  # #1016 — le Recording du contact, créé à la demande. Les contacts nés sans
  # utilisateur attribuable (imports, anciens chemins publics) n'en ont pas :
  # sans ça, une correction faite depuis l'inscription n'écrirait AUCUNE trace,
  # et l'historique CRM mentirait sur qui a changé quoi.
  def recording_for_spine
    recording || ensure_recording || reload_recording
  end

  # #1016 (ISC-852) — corriger les COORDONNÉES d'un contact et le dire dans son
  # historique. L'édition passe par la SPINE du contact : l'historique CRM ne doit
  # pas mentir sur qui a changé quoi, même quand la correction vient d'ailleurs
  # que Contacto. `source` dit d'où le geste est parti ; `fields`, ce qui a bougé.
  # Rend false (erreurs sur `errors`, doublon d'e-mail compris) sans rien tracer.
  # Partagé par l'écran d'inscription et l'API.
  def update_coordinates(attributes, actor:, source:)
    assign_attributes(attributes)
    changed_fields = changes.keys
    return false unless save

    if changed_fields.any?
      recording_for_spine&.record_event!(
        actor: actor, action: "updated",
        details: { "fields" => changed_fields, "source" => source }
      )
    end
    true
  end

  # ISC-1128 — une correction de la fiche passe par la SPINE du contact :
  # l'historique CRM ne doit pas mentir sur qui a changé quoi, même quand elle
  # part de la conception d'un projet. `saved_changes` et non `changes` capturé
  # avant `save` : le contact nettoie ses noms en `before_validation` (#1176), si
  # bien qu'une saisie qui ne diffère que par des espaces est « changée » avant
  # l'enregistrement et inchangée après. Rien n'est écrit quand rien n'a bougé.
  # Au modèle depuis la parité interface ↔ API (l'écran et l'API l'appellent).
  def record_update_event!(actor:, source:)
    fields = saved_changes.keys - %w[created_at updated_at]
    return if fields.empty?

    recording_for_spine&.record_event!(actor: actor, action: "updated",
                                       details: { "fields" => fields, "source" => source })
  end

  # #1016 — l'autre contact du hub, DE MÊME TYPE, qui porte déjà cet e-mail (nil
  # s'il n'y en a pas). Sert à la validation ET au message d'erreur, qui propose la
  # fusion en nommant le doublon.
  #
  # Pourquoi « de même type » : une personne et une organisation partagent
  # légitimement une adresse (`info@asso.exemple.be` est celle de l'association ET celle de
  # la personne qui relève la boîte). Le reste du code raisonne déjà ainsi — les
  # deux chemins de création cherchent dans `contacts.people`, et la fusion legacy
  # refuse explicitement d'unir deux `kind` différents (`Contact#merge_into!`,
  # `Legacy::ContactImporter`). Une unicité tous types confondus casserait cet
  # invariant-là pour en poser un autre.
  def email_twin_in_hub(address = email)
    return nil if address.blank? || hub_id.blank?

    scope = Contact.where(hub_id: hub_id, kind: kind).portant_address(address)
    scope = scope.where.not(id: id) if persisted?
    scope.first
  end

  # ── #1176 (ISC-1104) — LE NOM D'UN CONTACT, EN DEUX MÉTHODES ───────────────
  #
  # Arbitrage Michael du 2026-09-09 : « Arnaud GIRARDIN », nom de famille en
  # capitales. Ça distingue le nom du prénom à l'œil, et ça rend une fiche encore
  # inversée immédiatement repérable — c'est une fonction de lecture, pas une
  # coquetterie.
  #
  # MAIS les capitales sont un RENDU, jamais une donnée : la base garde
  # « Girardin », « van den Berg », « Di Rupo ». D'où deux méthodes et non une —
  # même couple que `User#display_name` / `User#full_name` posé par #1063, et
  # volontairement le même vocabulaire plutôt qu'un troisième.
  #
  # `display_name` — l'INTÉRIEUR : listes, pickers, écrans Contacto, fiche
  # contact, titre du `Recording` dans la spine.
  # `civil_name` — ce qui SORT de l'application : mailers, devis et PDF, portail
  # My Semisto, API privée, pièces comptables. Un e-mail qui écrit « Bonjour
  # Arnaud GIRARDIN » crie.
  def display_name
    return civil_name if organisation?

    [ first_name.presence, last_name.presence&.upcase ].compact_blank.join(" ").presence || email
  end

  # « Arnaud Girardin » — la casse civile, telle qu'elle est stockée. Repli sur
  # l'e-mail, jamais une chaîne vide ; jamais d'espace orphelin quand une moitié
  # manque.
  def civil_name
    if organisation?
      organisation_name.presence || email
    else
      [ first_name, last_name ].compact_blank.join(" ").presence || email
    end
  end

  # Compteurs pour l'écran de résumé de fusion (#29). Le nombre de liens additionne
  # les deux côtés (personne et organisation) de ContactLink.
  def participants_count_for_merge = participants.count
  def links_count_for_merge = links_as_person.count + links_as_organisation.count

  # 2026-10-24 (fusion de Clément Lecomte en 500, Sentry TERRANOVA-2026-1N) —
  # après un déploiement qui change une table, la première requête préparée de
  # chaque connexion lève `PreparedStatementCacheExpired` si elle tombe dans une
  # transaction : PostgreSQL refuse le vieux plan, et Rails ne peut pas rejouer
  # seul une requête au milieu d'une transaction. La transaction est annulée,
  # Rails vide le cache de la connexion : rejouer UNE fois le geste entier suffit.
  # Le bloc doit recharger ce qu'il touche (il repart d'une base intacte).
  def self.replayable_transaction
    already_replayed = false
    begin
      transaction { yield }
    rescue ActiveRecord::PreparedStatementCacheExpired
      raise if already_replayed

      already_replayed = true
      retry
    end
  end

  # Issue #29 — Fusion de contacts en double (Basecamp art. 1182, « Merge people »).
  # `self` = gagnant (winner), `other` = perdant (loser). Reporte TOUTES les FK
  # `contact_id` du perdant vers le gagnant, sans créer de doublon (idempotent),
  # supprime le perdant, et trace l'opération via un Event. Tout ou rien (transaction).
  #
  # Refusé si : même contact, kind différent, hub différent (isolation stricte).
  # Irréversible (comme Basecamp). Depuis C3 (v2), le fil du Recording du perdant
  # (commentaires, abonnés, boosts, favoris, renvois) et ses rôles Academy
  # (listes d'ids en jsonb) passent sur le gagnant avant sa suppression.
  def merge_into!(other, actor:)
    raise MergeError, "on ne peut pas fusionner un contact avec lui-même" if other.nil? || other.id == id
    raise MergeError, "les deux contacts doivent appartenir au même hub" unless other.hub_id == hub_id
    raise MergeError, "les deux contacts doivent être du même type" unless other.kind == kind

    merged_snapshot = { id: other.id, display_name: other.display_name }

    transaction do
      reassign_participants!(other)
      reassign_contact_tags!(other)
      reassign_contact_links!(other)
      reassign_other_emails!(other)
      reassign_transcript_speakers!(other)
      reassign_experience_trainer!(other)
      reassign_records!(other)
      reassign_project_holders!(other)
      reassign_session_feedbacks!(other)
      reassign_recording_thread!(other)
      reassign_list_ids!(other)
      reassign_relationship!(other)
      take_logo!(other)
      coordinates = contact_details_to_take_over(other)
      member_resumed = other.member_id if member_id.nil?
      resumption_notes = [ other.notes&.body&.to_html.presence, lost_contact_details(other, coordinates) ].compact.join("<br>")

      other.destroy!

      # Après la destruction : l'e-mail et le lien membre sont uniques par hub,
      # le perdant les portait encore.
      assign_attributes(coordinates)
      self.member_id = member_resumed if member_resumed
      save! if changed?
      resume_notes!(resumption_notes)

      record_merge_event!(actor: actor, merged: merged_snapshot)
    end

    self
  end

  private

  # A new website (or, without one, a new e-mail): its logo is fetched in the
  # background. The one found on the former site goes, it may be another's.
  def look_for_logo
    return unless organisation? && !demo?

    changed = saved_change_to_website_url? || (website_url.blank? && saved_change_to_email?)
    return if !changed || OrganisationLogo.locked?(self)

    OrganisationLogo.remove!(self, source: nil) if logo_source == "website"
    OrganisationLogoJob.perform_later(self) if OrganisationLogo.site_for(self)
  end

  # The logo follows the merge when the kept card has none.
  def take_logo!(other)
    return if logo.attached? || !other.logo.attached?

    other.logo.attachment.update_columns(record_id: id)
    update_columns(logo_source: other.logo_source)
    [ self, other ].each { |contact| contact.association(:logo_attachment).reset }
  end

  # Une invitation au stage s'adresse à une PERSONNE joignable : sans e-mail,
  # aucun membre ne peut être retrouvé, donc aucun profil où répondre. Et le
  # membre ainsi retrouvé ne doit pas déjà appartenir à une autre fiche du hub
  # (`index_contacts_on_hub_and_member`) — c'est alors un doublon à fusionner.
  def internship_invitation_reachable
    return errors.add(:internship_invited, :person_only) unless person?
    return if member_id.present?
    return errors.add(:internship_invited, :email_required) if email.blank?

    candidate = Member.find_by_any_email(email)
    if candidate && Contact.where(hub_id: hub_id, member_id: candidate.id).where.not(id: id).exists?
      errors.add(:internship_invited, :member_taken)
    end
  end

  def deliver_internship_invitation
    self.send_internship_invitation = false
    MySemistoMailer.internship_invitation(self).deliver_later
    MySemistoMailer.internship_invitation(self, copy: true).deliver_later if ENV["MAIL_BCC_ALL"].present?
  end

  def link_member_for_internship
    self.member = Member.for_email!(email, name: civil_name)
  end

  # 2026-10-22 — les pièces comptables et les ventes suivent la personne. Sans
  # ça, `revenues.contact_id` et `expenses.supplier_contact_id` (clés sans
  # `ON DELETE`) faisaient échouer toute fusion d'un contact créé par Stripe
  # (#1616) ou par Billit (#1621) — justement les doublons à fusionner.
  def reassign_records!(other)
    Revenue.where(contact_id: other.id).update_all(contact_id: id)
    Expense.where(supplier_contact_id: other.id).update_all(supplier_contact_id: id)
    Expense.where(beneficiary_contact_id: other.id).update_all(beneficiary_contact_id: id)
    Shop::Sale.where(contact_id: other.id).update_all(contact_id: id)
    SalesInvoice.where(contact_id: other.id).update_all(contact_id: id)
    # C3 (v2) : un subside dont le perdant était le financeur restait sans
    # financeur (`funded_subsidies`, dependent: :nullify) : il suit la fiche gardée.
    Subsidy.where(funder_id: other.id).update_all(funder_id: id)
  end

  # C3 (v2) : LE FIL DE LA FICHE ABSORBÉE NE SE PERD PLUS. Ses commentaires
  # (les enfants de son `Recording`) passent sous le `Recording` de la fiche
  # gardée, avec ses abonnés ; sans ça, `other.destroy!` les détruisait avec
  # leur parent. Les abonnés déjà abonnés à la fiche gardée ne sont pas
  # doublés (`idx_subscriptions_unique`).
  def reassign_recording_thread!(other)
    theirs = other.recording
    return unless theirs

    mine = recording_for_spine
    return unless mine

    Recording.where(parent_id: theirs.id).update_all(parent_id: mine.id, bucket_id: mine.bucket_id)
    already = mine.subscriptions.pluck(:user_id)
    theirs.subscriptions.where.not(user_id: already).update_all(subscribable_id: mine.id)
    # Les boosts, les favoris (un par personne) et les renvois qui pointaient
    # vers la fiche absorbée la suivent aussi.
    theirs.boosts.update_all(boostable_id: mine.id)
    already = mine.bookmarks.pluck(:user_id)
    theirs.bookmarks.where.not(user_id: already).update_all(bookmarkable_id: mine.id)
    already = mine.incoming_references.pluck(:source_recording_id) + [ mine.id ]
    theirs.incoming_references.where.not(source_recording_id: already).update_all(target_recording_id: mine.id)
    other.association(:recording).reset
  end

  # C3 (v2) : LES RÔLES ACADEMY SUIVENT LA FICHE GARDÉE. Quatre listes d'ids en
  # jsonb (sans clé étrangère) citent des contacts : l'accès et l'animation d'un
  # projet, l'animation d'une séance, les formateurs d'un type de formation.
  # Sans ça, la fiche gardée perdait ces rôles en silence. Tout se lit dans le
  # hub du contact ; une séance n'a pas de hub, on y arrive par son projet.
  def reassign_list_ids!(other)
    class_sessions = ScheduleEntry.joins("INNER JOIN recordings ON recordings.recordable_type = 'ScheduleEntry' " \
                                  "AND recordings.recordable_id = schedule_entries.id " \
                                  "AND recordings.bucket_type = 'Project' " \
                                  "INNER JOIN projects ON projects.id = recordings.bucket_id")
                           .where(projects: { hub_id: hub_id })
    n = [ other.id ].to_json
    t = [ other.id.to_s ].to_json
    [
      [ Project.where(hub_id: hub_id).where("projects.access_contact_ids @> ?::jsonb OR projects.access_contact_ids @> ?::jsonb", n, t), "access_contact_ids" ],
      [ Project.where(hub_id: hub_id).where("projects.facilitator_ids @> ?::jsonb OR projects.facilitator_ids @> ?::jsonb", n, t), "facilitator_ids" ],
      [ class_sessions.where("schedule_entries.facilitator_ids @> ?::jsonb OR schedule_entries.facilitator_ids @> ?::jsonb", n, t), "facilitator_ids" ],
      [ SessionProgramItem.where(project_id: Project.where(hub_id: hub_id).select(:id))
                          .where("session_program_items.facilitator_ids @> ?::jsonb OR session_program_items.facilitator_ids @> ?::jsonb", n, t), "facilitator_ids" ],
      [ IdeaNote.where(hub_id: hub_id).where("idea_notes.facilitator_ids @> ?::jsonb OR idea_notes.facilitator_ids @> ?::jsonb", n, t), "facilitator_ids" ],
      [ TrainingType.where(hub_id: hub_id).where("training_types.trainer_ids @> ?::jsonb OR training_types.trainer_ids @> ?::jsonb", n, t), "trainer_ids" ]
    ].each do |cites, column|
      cites.klass.where(id: cites.select(:id)).find_each do |row|
        ids = Array(row[column]).map { |v| v.to_i == other.id ? id : v.to_i }.uniq
        row.update_columns(column => ids)
      end
    end
  end

  # Porteur d'un design : une ligne par (projet, contact). Si les deux fiches
  # portaient le même projet, on garde la nôtre, porteur principal si l'une
  # l'était.
  def reassign_project_holders!(other)
    ProjectHolder.where(contact_id: other.id).find_each do |theirs|
      mine = ProjectHolder.find_by(project_id: theirs.project_id, contact_id: id)
      if mine
        mine.update_columns(primary: true) if theirs.primary? && !mine.primary?
        theirs.delete
      else
        theirs.update_columns(contact_id: id)
      end
    end
  end

  # Un avis par séance et par contact : celui du perdant ne passe que si le
  # gagnant n'en a pas laissé sur la même séance.
  def reassign_session_feedbacks!(other)
    already = SessionFeedback.where(contact_id: id).pluck(:schedule_entry_id)
    SessionFeedback.where(contact_id: other.id, schedule_entry_id: already).update_all(contact_id: nil)
    SessionFeedback.where(contact_id: other.id).update_all(contact_id: id)
  end

  # Ce que le perdant savait et que le gagnant ignore : jamais on n'écrase un
  # champ rempli, on ne comble que les vides.
  RESUMED_FIELDS = %w[email first_name last_name organisation_name phone region linkedin_url website_url vat_number
                     street postal_code city country].freeze

  def contact_details_to_take_over(other)
    RESUMED_FIELDS.select { |field| self[field].blank? && other[field].present? }
                 .reject { |field| field == "linkedin_url" && linkedin_outside_web?(other) }
                 .index_with { |field| other[field] }
  end

  # Durcissement (UrlWeb) : un LinkedIn ancien qui n'est pas une adresse web
  # ne se reprend pas (il ferait échouer toute la fusion) ; il part aux notes.
  def linkedin_outside_web?(other)
    other.linkedin_url.present? && UrlWeb.sure(UrlWeb.normalize(other.linkedin_url)).nil?
  end

  # Une adresse ou un téléphone DIFFÉRENTS de ceux qu'on garde ne se perdent
  # pas : ils passent dans les notes, d'où on les retrouve par la recherche.
  def lost_contact_details(other, coordinates)
    rows = { "email" => "Autre adresse", "phone" => "Autre téléphone" }.filter_map do |field, label|
      value = other[field].to_s.strip
      next if value.blank? || coordinates.key?(field) || value.casecmp?(self[field].to_s.strip)

      "#{label} (fiche fusionnée) : #{ERB::Util.html_escape(value)}"
    end
    if other.member_id && member_id && other.member_id != member_id
      rows << "Autre membre (fiche fusionnée) : #{ERB::Util.html_escape(other.member&.name.presence || "##{other.member_id}")}"
    end
    rows << "LinkedIn (fiche fusionnée) : #{ERB::Util.html_escape(other.linkedin_url.to_s.strip)}" if linkedin_outside_web?(other)
    rows.any? ? "<p>#{rows.join('<br>')}</p>" : nil
  end

  def resume_notes!(their)
    return if their.blank? || ActionText::Content.new(their).to_plain_text.strip.empty?

    our = notes&.body
    self.notes = our.present? && our.to_plain_text.strip.present? ? "#{our.to_html}<br>#{their}" : their
    save!
  end

  # Semisto Experience — le formateur invité du contact absorbé passe au contact
  # gardé ; s'ils l'étaient tous les deux, ses propositions rejoignent le nôtre.
  def reassign_experience_trainer!(other)
    theirs = ExperienceTrainer.find_by(contact_id: other.id)
    return unless theirs

    mine = ExperienceTrainer.find_by(contact_id: id)
    if mine
      [ ExperienceProposal, ExperienceBroadcast, Expense ].each do |model|
        model.where(experience_trainer_id: theirs.id).update_all(experience_trainer_id: mine.id)
      end
      theirs.destroy!
    else
      theirs.update!(contact_id: id)
    end
    other.reload
  end

  # #1176 (ISC-1099). `organisation_name` n'est PAS touché : arbitrage Michael
  # « les noms seuls ».
  def normalize_names
    self.first_name = ContactNameNormalizer.clean(first_name)
    self.last_name  = ContactNameNormalizer.clean(last_name)
  end

  def saved_change_to_name?
    saved_change_to_first_name? || saved_change_to_last_name? || saved_change_to_organisation_name?
  end

  # #1176 (ISC-1103). Le titre du `Recording` est le nom AFFICHÉ (« Arnaud
  # GIRARDIN ») — c'est ce que la recherche, l'activité et la corbeille montrent,
  # et `ensure_recording` l'écrit déjà ainsi à la création. `Member#name`, lui,
  # reçoit le nom CIVIL : c'est un champ nom recopié dans un autre modèle, pas un
  # rendu (#1063, ISC-969 : `Member#name` = « Prénom Nom »).
  #
  # Best-effort des deux côtés : un contact sans `Recording` (import legacy,
  # ancien chemin public) ou sans membre lié ne doit pas voir son édition
  # échouer pour autant.
  def resynchronize_name
    recording&.update!(title: display_name)
    member.update!(name: civil_name) if member && member.name != civil_name
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.warn("[Contact##{id}] resynchronisation du nom échouée : #{e.message}")
  end

  def vat_number_valid
    errors.add(:vat_number, :invalid_vat_number) unless VatNumber.valid?(vat_number)
  end

  def email_free_in_hub
    return if email_twin_in_hub.nil?

    errors.add(:email, :taken_in_hub)
  end

  # #1110 — les VOIX de réunion que le perdant portait suivent le gagnant. Sans
  # ça, fusionner deux « Coralie Haddadi » effacerait son nom de tous les
  # transcripts où elle parlait (la clé étrangère est en `on_delete: :nullify`,
  # qui est le filet et non le chemin).
  def reassign_transcript_speakers!(loser)
    MeetingTranscriptSpeaker.where(contact_id: loser.id).update_all(contact_id: id)
  end

  # Participant.contact_id : pas de contrainte d'unicité → simple réassignation.
  def reassign_participants!(loser)
    Participant.where(contact_id: loser.id).update_all(contact_id: id)
  end

  # ContactTag.contact_id : unique (contact_id, tag_id). On ne déplace que les tags
  # que le gagnant n'a pas déjà ; les doublons sont jetés.
  def reassign_contact_tags!(loser)
    existing_tag_ids = ContactTag.where(contact_id: id).pluck(:tag_id)
    ContactTag.where(contact_id: loser.id, tag_id: existing_tag_ids).delete_all
    ContactTag.where(contact_id: loser.id).update_all(contact_id: id)
  end

  # Ses autres adresses, sauf celles que le gagnant porte déjà.
  def reassign_other_emails!(loser)
    already = other_emails.pluck(:email) + [ email.to_s.strip.downcase ]
    loser.other_emails.where(email: already).delete_all
    loser.other_emails.update_all(contact_id: id)
    loser.other_emails.reset
  end

  # ContactLink : DEUX FK (person_contact_id, organisation_contact_id), paire unique.
  # Le perdant peut être le côté personne OU le côté organisation. On déplace chaque
  # côté en évitant les doublons sur la paire résultante.
  def reassign_contact_links!(loser)
    # Côté personne : (loser, org) → (winner, org). Doublon si (winner, org) existe déjà.
    existing_org_ids = ContactLink.where(person_contact_id: id).pluck(:organisation_contact_id)
    ContactLink.where(person_contact_id: loser.id, organisation_contact_id: existing_org_ids).delete_all
    ContactLink.where(person_contact_id: loser.id).update_all(person_contact_id: id)

    # Côté organisation : (person, loser) → (person, winner). Doublon si (person, winner) existe déjà.
    existing_person_ids = ContactLink.where(organisation_contact_id: id).pluck(:person_contact_id)
    ContactLink.where(organisation_contact_id: loser.id, person_contact_id: existing_person_ids).delete_all
    ContactLink.where(organisation_contact_id: loser.id).update_all(organisation_contact_id: id)
  end

  # The CRM (2026-12-24): what was said with the loser and what is to be done
  # with them follow the person; the winner's referent stays, else the loser's.
  def reassign_relationship!(loser)
    ContactInteraction.where(contact_id: loser.id).update_all(contact_id: id)
    ContactTask.where(contact_id: loser.id).update_all(contact_id: id)
    ContactRequest.where(contact_id: loser.id).update_all(contact_id: id)
    taken = ContactListEntry.where(contact_id: id).pluck(:contact_list_id)
    ContactListEntry.where(contact_id: loser.id, contact_list_id: taken).delete_all
    ContactListEntry.where(contact_id: loser.id).update_all(contact_id: id)
    self.referent_id ||= loser.referent_id
  end

  # Trace « Fusions récentes » : Event horodaté ciblant le Recording du gagnant
  # (apparaît dans le journal d'activité de la fiche). Best-effort sur la cible.
  def record_merge_event!(actor:, merged:)
    target = recording || self
    Event.create!(
      bucket: recording&.bucket,
      target: target,
      actor: actor,
      action: "merged",
      details: { "merged_contact_id" => merged[:id], "merged_display_name" => merged[:display_name] }
    )
  end

  def ensure_recording
    return if recording.present?
    creator = Current.user || hub.memberships.where(role: "admin").order(:created_at).first&.user || hub.users.first
    return unless creator

    bucket = hub.hq_project || hub.ensure_hq!(creator)
    Recording.create!(bucket: bucket, creator: creator, recordable: self, title: display_name)
  end
end
