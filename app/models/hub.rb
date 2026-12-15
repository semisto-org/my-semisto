class Hub < ApplicationRecord
  has_many :memberships, dependent: :destroy
  has_many :users, through: :memberships
  # Bibliothèque de modèles de liste (leur « To-do List Templates »).
  has_many :todolist_templates, dependent: :destroy

  # « Rename project tools » — le nom que porteront les outils des PROCHAINS
  # projets. Chez eux : « the new name will be used moving forward. Changes won't
  # affect existing projects and templates. » Un projet déjà créé garde donc le
  # sien : renommer une intention n'a pas à réécrire l'histoire.
  def tool_name_for(kind)
    custom_tool_names[kind.to_s].presence || I18n.t("ui.tool_#{kind}", default: kind.to_s.titleize)
  end

  # Le nom d'origine, celui qu'on retrouve en vidant la case.
  def default_tool_name_for(kind) = I18n.t("ui.tool_#{kind}", default: kind.to_s.titleize)

  def custom_tool_name?(kind) = custom_tool_names[kind.to_s].present?

  # « Change message categories » — les catégories que porteront les PROCHAINS
  # projets. Même règle que les noms d'outils : « Changes you make below won't
  # apply to existing projects. » Un projet garde les siennes, et peut toujours
  # en ajouter localement.
  #
  # Vide = les cinq d'origine, celles de leur écran rendues en français.
  def seed_message_categories
    return MessageCategory.coded_defaults if default_message_categories.blank?

    # Pas de filtre ici : c'est `replace_message_categories!` qui refuse une ligne
    # sans nom, à l'ÉCRITURE. Filtrer aux deux endroits laisse les deux gardes se
    # couvrir l'une l'autre — j'ai retiré celle de l'écriture et aucun test n'a
    # rougi. Une seule couche décide.
    default_message_categories.map { |c| { emoji: c["emoji"].presence, name: c["name"] } }
  end

  def custom_message_categories? = default_message_categories.present?

  # Remplace la liste EN BLOC : elle s'édite comme un tout, et un remplacement
  # atomique évite les états intermédiaires où l'ordre ne veut plus rien dire.
  def replace_message_categories!(entries)
    nettoyees = Array(entries).filter_map do |entry|
      nom = entry[:name].to_s.strip
      next if nom.blank?

      { "emoji" => entry[:emoji].to_s.strip.presence, "name" => nom }
    end
    update!(default_message_categories: nettoyees)
  end

  # Une case vidée EFFACE la personnalisation au lieu d'enregistrer une chaîne
  # vide : sans ça, l'outil s'appellerait « » et le défaut ne reviendrait jamais.
  def rename_tool!(kind, name)
    raise ArgumentError, "type d'outil inconnu" unless Tool::KINDS.include?(kind.to_s)

    noms = custom_tool_names.dup
    name.to_s.strip.presence ? noms[kind.to_s] = name.strip : noms.delete(kind.to_s)
    update!(custom_tool_names: noms)
  end

  # ── #1025 — CE HUB éteint un type d'outil ────────────────────────────────────
  #
  # Posé à côté du renommage, sur le même patron et avec la même validation du
  # type inconnu : c'est la même famille de réglage (« ce que ce hub fait de son
  # outillage »), et les deux se lisent de la même façon.
  #
  # ÉTEINDRE N'EST PAS SUPPRIMER (doctrine `Tool::HIDDEN_KINDS`, 2026-08-03) :
  # rien n'est détruit, aucun `Tool` n'est retiré, aucun recording n'est jeté.
  # Un aller-retour rend exactement ce qu'il y avait. La liste ne porte QUE des
  # types basculables : accepter `palette` y écrirait une ligne sans effet, que
  # personne ne saurait ensuite retirer depuis l'écran.
  def tool_disabled?(kind) = disabled_tools.include?(kind.to_s)

  def disable_tool!(kind)
    verifie_type_basculable!(kind)
    return if tool_disabled?(kind)

    update!(disabled_tools: disabled_tools + [ kind.to_s ])
  end

  def enable_tool!(kind)
    verifie_type_basculable!(kind)
    return unless tool_disabled?(kind)

    update!(disabled_tools: disabled_tools - [ kind.to_s ])
  end

  # Combien de projets VIVANTS du hub portent cet outil aujourd'hui — la portée
  # du geste, annoncée avant le clic. Une requête groupée et pas une par ligne :
  # l'écran en affiche treize. Les gabarits et les projets à la corbeille ne
  # comptent pas — ce ne sont pas des projets qu'on ouvre.
  def projects_using_tool_counts
    projects.active.where(is_template: false)
            .joins(:tools).group("tools.kind").distinct.count("projects.id")
  end

  # Avant les projets et les pôles : une clôture pointe les deux (2026-10-07).
  has_many :contribution_closings, dependent: :delete_all
  has_many :experience_share_rules, dependent: :delete_all # après les clôtures, qui les citent
  # Semisto Experience — détruits AVANT projets, contacts, types et lieux, qu'ils référencent (FK).
  has_many :experience_broadcasts, dependent: :destroy
  has_many :training_messages, dependent: :destroy # 2026-10-24 — emails aux participant·es
  has_many :experience_messages, dependent: :delete_all
  has_many :experience_relays, dependent: :destroy
  has_many :experience_proposals, dependent: :destroy # ISC-204 (Academio — propositions Experience)
  has_many :experience_trainers, dependent: :destroy # ISC-204 (Academio — formateurs Experience)
  has_many :experience_agreements, dependent: :destroy # ISC-204 (Academio — convention Experience)
  has_many :experience_slots, dependent: :destroy # ISC-204 (Academio — créneaux Experience)
  has_many :projects, dependent: :destroy
  has_many :hub_exports, dependent: :destroy # #813 — les archives d'export du hub
  has_many :contacts, dependent: :destroy
  has_many :tags, dependent: :destroy # ISC-35 (étiquettes CRM scopées hub)
  has_many :ping_conversations, dependent: :destroy
  has_many :folders, dependent: :destroy
  has_many :poles, dependent: :destroy
  has_many :contribution_rules, dependent: :delete_all # contribution des pôles au pot commun
  # Semos (epic #826) — de la monnaie : un hub qui en porte ne s'efface pas en silence.
  has_many :semos_policies, dependent: :restrict_with_error
  has_many :semos_accounts, dependent: :restrict_with_error
  has_many :semos_charter_acceptances, dependent: :restrict_with_error
  has_many :semos_outlets, dependent: :restrict_with_error
  has_many :semos_redemptions, dependent: :restrict_with_error
  has_many :meeting_types, dependent: :destroy # Phase 12 T1 (référentiel Réunions)
  has_many :training_locations, dependent: :destroy # ISC-204 (référentiel Academio)
  has_many :training_types, dependent: :destroy # ISC-204 (référentiel Academio)
  has_many :finance_categories, dependent: :destroy # #387 (référentiel Administratio)
  has_many :training_holidays, dependent: :destroy # ISC-204 (référentiel Academio — jours sans formation)
  has_many :idea_notes, dependent: :destroy # ISC-204 (Academio — backlog d'idées d'activités)
  has_many :promo_codes, dependent: :destroy # ISC-204 (Academio — codes promo des inscriptions)
  # 2026-12-09 : les bons-cadeaux Academy : ce qu'on peut offrir, et ce qui a été offert.
  has_many :gift_vouchers, dependent: :destroy
  has_many :gift_voucher_kinds, -> { order(:position, :id) }, dependent: :destroy
  # 2026-12-15 : les commandes entreprises (après les bons, qui les citent).
  has_many :gift_voucher_orders, dependent: :destroy
  has_many :polls, dependent: :destroy # ISC-204 (Academio — sondages, 2026-10-22)
  has_many :carnets, dependent: :destroy # ISC-204 (My Semisto — carnets PDF des membres, 2026-10-23)
  has_many :carnet_requests, dependent: :destroy # ISC-204 (carnets, phase 2 : sujets demandés)
  has_many :carnet_team_members, dependent: :delete_all # ISC-204 (carnets : relecteurs, graphiste)
  has_many :marketplace_listings, dependent: :restrict_with_error # ISC-204 (marketplace des membres)
  has_many :marketplace_moderators, dependent: :delete_all # ISC-204 (marketplace : modération)
  has_many :marketplace_rewards, dependent: :restrict_with_error # ISC-204 (0,1 Semos par annonce validée)
  has_many :marketplace_orders, dependent: :restrict_with_error # ISC-204 (échanges entre membres)
  has_many :cash_accounts, dependent: :destroy # Administratio (finances) — caisse + comptes
  has_many :fiscal_years, dependent: :destroy # exercices comptables par structure (audit 2026-10-20)
  has_many :subsidies, dependent: :destroy # subsides (priorité 6)
  has_many :administrative_deadlines, dependent: :destroy # échéancier administratif (2026-10-29)
  has_many :coda_imports, dependent: :destroy # imports d'extraits CODA (priorité 7)
  has_many :budgets, dependent: :destroy # budget annuel par structure (audit 2026-10-20, priorité 6)
  has_many :structures, dependent: :destroy # structures juridiques (ASBL…)
  has_many :transactions, through: :cash_accounts # grand livre du hub (via les comptes)
  has_many :member_enrollments, dependent: :destroy # Epic #355 — membres de l'ASBL rattachés au hub
  has_many :membership_applications, dependent: :destroy # adhésion en autonomie (/join/:hub)
  has_many :membership_fee_rates, dependent: :destroy # Epic #355 — barème des cotisations
  has_many :general_assemblies, dependent: :destroy # Epic #355 (P5) — Assemblées Générales
  has_many :board_mandates, dependent: :destroy # gouvernance (audit 2026-10-20, priorité 4) — mandats au CA
  has_many :vat_adjustments, dependent: :destroy # TVA (2026-10-22) — régularisations 61/62
  has_many :vat_declarations, dependent: :destroy # TVA (audit 2026-10-20, priorité 5) — déclarations déposées
  has_many :effectif_requests, dependent: :destroy # Epic #355 (P6) — demandes devenir-effectif
  has_many :expenses, dependent: :destroy # Administratio (finances) — dépenses
  has_many :revenues, dependent: :destroy # Administratio (finances) — recettes
  has_many :sales_invoices, dependent: :destroy # factures de vente émises dans Administratif (2026-10-27)
  has_many :invoice_email_templates, dependent: :destroy # leur message par structure / pôle (2026-10-29)
  has_many :billit_invoices, dependent: :destroy # factures de vente Billit à traiter (2026-10-20)
  has_many :mileage_claims, dependent: :destroy # #372 — notes de frais kilométriques
  has_many :volunteer_allowances, dependent: :destroy # défraiements forfaitaires (priorité 8)
  has_many :shop_products, class_name: "Shop::Product", dependent: :destroy # Comptoir (8.3b)
  has_many :shop_sales, class_name: "Shop::Sale", dependent: :destroy # Comptoir (8.3b)
  has_many :nova_skill_repos, dependent: :destroy
  has_many :nova_skills, dependent: :destroy # ISC-618 — les savoirs écrits dans Terranova
  has_many :groups, dependent: :destroy
  has_many :nova_usage_events, dependent: :destroy # ISC-105 (Nova cost accounting)

  # ── Fiscalité (ISC-222, volet TVA — 2026-07-06) ────────────────────────────
  # Les taux de TVA NUMÉRIQUES sont une configuration PAR HUB (« aucun paramètre
  # pays en dur ») ; `exempt`/`intracom` sont des clés universelles hors config,
  # ajoutées aux options. Édition : /hub_settings/fiscality (admins du hub).
  DEFAULT_VAT_RATES  = %w[0 6 12 21].freeze # défaut de la colonne (hubs belges existants)
  UNIVERSAL_VAT_KEYS = %w[exempt intracom].freeze
  # Côté ACHATS seulement : la pièce a supporté de la TVA qu'on ne récupère pas
  # (ticket de caisse sans facture, frais de réception…). Elle n'est pas
  # « exonérée » : le TTC est le coût, rien ne va en grille 59.
  EXPENSE_ONLY_VAT_KEYS = %w[non_deductible].freeze
  VAT_RATE_FORMAT    = /\A\d{1,3}(\.\d{1,2})?\z/

  validate do
    errors.add(:vat_rates, :empty_list) if vat_rates.blank?
    errors.add(:vat_rates, :decimal_comma, text: @vat_rates_decimal_comma) if @vat_rates_decimal_comma
    Array(vat_rates).each do |rate|
      next if rate.to_s.match?(VAT_RATE_FORMAT) && rate.to_s.to_d <= 100
      errors.add(:vat_rates, :invalid_rate, rate: rate)
    end
  end

  # Retirer un taux que des pièces du hub portent encore les rendrait
  # invalides (toute modification refusée), et le formulaire v1 les
  # réécrirait en silence à 0 %. On refuse donc, en nommant le taux et le
  # nombre de pièces : on retire un taux quand plus rien ne s'en sert.
  validate :removed_vat_rates_unused, if: -> { persisted? && will_save_change_to_vat_rates? }

  # Les pièces et les produits de la boutique dont le taux est contrôlé
  # contre ceux du hub.
  def vat_rate_usage(rate)
    [
      Expense.where(hub_id: id).where(vat_rate: rate),
      Expense.where(hub_id: id).where(eu_vat_rate: rate),
      ExpenseLine.joins(:expense).where(expenses: { hub_id: id }).where(vat_rate: rate),
      Revenue.where(hub_id: id).where(vat_rate: rate),
      RevenueLine.joins(:revenue).where(revenues: { hub_id: id }).where(vat_rate: rate),
      SalesInvoiceLine.joins(:sales_invoice).where(sales_invoices: { hub_id: id }).where(vat_rate: rate),
      Shop::Product.where(hub_id: id).where(vat_rate: rate)
    ].sum { |scope| scope.unscope(where: :deleted_at).count }
  end

  def removed_vat_rates_unused
    removed = Array(vat_rates_in_database).map(&:to_s) - Array(vat_rates).map(&:to_s)
    removed.each do |rate|
      count = vat_rate_usage(rate)
      errors.add(:vat_rates, :rate_in_use, rate: rate, count: count) if count.positive?
    end
  end
  private :removed_vat_rates_unused

  def vat_rate_options = vat_rates + UNIVERSAL_VAT_KEYS
  def expense_vat_rate_options = vat_rate_options + EXPENSE_ONLY_VAT_KEYS

  # Taux « standard » du hub (le plus élevé) — pré-sélection des formulaires.
  def default_vat_rate = vat_rates.max_by(&:to_f) || "0"

  def vat_rates_text = vat_rates.join(", ")

  # Saisie libre « 0, 6, 12, 21 » (décimales avec un POINT : « 5.5 » — la virgule
  # est un séparateur). Normalise (« 04 »→« 4 », « 5.50 »→« 5.5 »), dédoublonne,
  # trie ; les jetons invalides sont conservés pour que la validation les nomme.
  def vat_rates_text=(text)
    # « 5,5 » : une virgule ENTRE deux chiffres est une décimale à la belge,
    # que la liste lirait comme deux taux (5 et 5). On refuse plutôt que de
    # deviner ; la validation le dit.
    @vat_rates_decimal_comma = text.to_s[/\d+,\d+/]
    self.vat_rates = text.to_s.split(/[,;\s]+/)
                         .map { |token| token.sub(/%\z/, "").strip }
                         .reject(&:blank?)
                         .map { |token| token.match?(VAT_RATE_FORMAT) ? format("%g", token.to_d) : token }
                         .uniq.sort_by(&:to_f)
  end

  # ISC-237 — le hub ne se crée QUE via l'interface réseau superadmin. Provisioning
  # scripté et transactionnel (« hub clé-en-main », north-star B) : le hub lui-même,
  # son admin initial (User + invitation par email), le projet HQ, les pôles par
  # défaut, et Nova comme coéquipière. Tout ou rien — un slug en doublon fait échouer
  # la validation et annule l'ensemble (aucun hub/projet/membership partiel).
  #
  # Retourne [hub, admin_user, invited?]. L'envoi du mail d'invitation est laissé à
  # l'appelant (hors transaction) : `PasswordsMailer.reset(admin).deliver_later` si
  # `invited?`, pour que l'admin fraîchement créé pose son mot de passe.
  def self.provision!(name:, admin_email:, slug: nil, locale: "fr", country: nil, currency: "EUR", admin_name: nil)
    email = admin_email.to_s.strip.downcase
    raise ArgumentError, "admin_email is required" if email.blank?

    transaction do
      hub = create!(name: name, slug: slug.presence, default_locale: locale.presence || "fr",
                    country: country.presence, currency: currency.presence || "EUR")

      admin = User.find_or_initialize_by(email_address: email)
      invited = admin.new_record?
      if invited
        admin.full_name = admin_name.presence # #1063 — découpé au premier espace
        admin.kind = "human"
        admin.password = SecureRandom.hex(16) # posé ensuite via le lien d'invitation
        admin.save!
      end

      # #405 — la structure par défaut AVANT toute adhésion : depuis la phase 2, une
      # adhésion (créée par `Membership#ensure_member_enrollment`) exige une structure.
      # La migration de phase 1 n'en seedait que pour les hubs existants.
      hub.ensure_default_structure!
      hub.memberships.create!(user: admin, role: "admin")
      hub.ensure_hq!(admin)            # projet HQ (ISC-38)
      hub.ensure_default_poles!        # pôles canoniques
      Membership.find_or_create_by!(user: User.nova, hub: hub) { |m| m.role = "member" } # Nova

      [ hub, admin, invited ]
    end
  end

  # ── ISC-1130 (#1181) — LE HUB PRODUIT ───────────────────────────────────────
  #
  # Terranova est un produit UNIQUE : sa feuille de route ne peut pas être
  # scindée par hub (décision Michael 2026-09-09, D1). Elle a pourtant besoin
  # d'un bucket pour vivre, puisque tout, chez nous, est un `Recording` dans un
  # projet. D'où ce hub-ci : il n'a pas de collectif, il a un produit.
  #
  # Personne n'en est membre hormis Nova et l'admin de provisioning — et c'est
  # ce qui le tient HORS du sélecteur de hub de tout le monde, sans une seule
  # ligne ajoutée au sélecteur : l'absence de `Membership` suffit.
  #
  # Idempotent : deux appels, un hub. Appelé par les seeds ET par la migration
  # de données `CreateProductHub`, qui ne recopie donc rien.
  PRODUCT_SLUG = "terranova".freeze
  PRODUCT_NAME = "Terranova".freeze
  PRODUCT_FALLBACK_ADMIN_EMAIL = "hello@semisto.org".freeze

  # Le hub produit n'est pas une association : on n'y adhère pas, on n'y
  # cotise pas. Ses accès (l'admin de provisioning) n'ouvrent donc AUCUNE
  # adhésion — sans quoi « Mon adhésion » affichait une carte « Terranova ».
  def product? = slug == PRODUCT_SLUG

  def self.product!
    existant = find_by(slug: PRODUCT_SLUG)
    return existant.tap { product_grant_for_nova!(existant) } if existant

    hub, = provision!(name: PRODUCT_NAME, slug: PRODUCT_SLUG, locale: "fr",
                      admin_email: product_admin_email, country: "BE")
    hub.update!(timezone: "Europe/Brussels")
    product_grant_for_nova!(hub)
    hub
  rescue ActiveRecord::RecordNotUnique
    # Deux processus au coude à coude (déploiement + seeds) : le second retrouve
    # ce que le premier a posé plutôt que d'échouer.
    find_by!(slug: PRODUCT_SLUG)
  end

  # L'admin de provisioning : le premier superadmin existant, à défaut l'adresse
  # de l'équipe. On ne CRÉE pas un compte fantôme quand un vrai pilote existe.
  def self.product_admin_email
    User.where(superadmin: true).order(:id).pick(:email_address).presence ||
      PRODUCT_FALLBACK_ADMIN_EMAIL
  end

  # ISC-1134 — Nova porte le grant `builder` : elle est la cheffe de produit du
  # Builder (B5), et ses pouvoirs de traitement ne peuvent pas dépendre d'un
  # geste humain qu'on aurait oublié. Global (hub nul), tracé sur ce hub.
  def self.product_grant_for_nova!(hub)
    nova = User.nova
    InterfaceGrant.find_or_create_by!(user: nova, interface: "builder", hub_id: nil) do |grant|
      grant.source_hub = hub
    end
  end

  # ISC-238 — agrégats réseau (jamais le contenu, ISC-241). Un objet valeur dédié.
  def stats = HubStats.new(self)

  # #405 — structure juridique par défaut du hub (une ASBL au nom du hub), créée à
  # la demande. Miroir du seed de la migration `CreateStructures` pour tout hub né
  # après elle. Idempotent.
  def ensure_default_structure!
    structures.find_by(default: true) || structures.create!(name: name, vat_regime: "normal", default: true, position: 0)
  end

  # Seed the canonical pôles for this hub the first time Adminland opens them.
  def ensure_default_poles!
    return if poles.exists?
    Pole::CANONICAL_KEYS.each_with_index do |key, i|
      poles.create!(canonical_key: key, label: Pole::DEFAULT_LABELS[key], enabled: true, position: i)
    end
  end

  # Ajouter un pôle EN BAS de la liste, actif. Une seule écriture pour l'écran
  # des Réglages et l'API (`POST /api/v1/hub_settings/poles`).
  def add_pole!(label)
    poles.create!(label: label, enabled: true, position: poles.count)
  end

  # #387 — ajouter une catégorie de saisie EN BAS de la liste, active ; « both »
  # (dépenses ET recettes) faute de précision. Même écriture pour l'écran et
  # l'API (`POST /api/v1/hub_settings/finance_categories`).
  def add_finance_category!(label:, kind: nil)
    finance_categories.create!(label: label, kind: kind.presence || "both", enabled: true,
                               position: finance_categories.count)
  end

  # ISC-38 — every hub has a default HQ project. Called at provisioning (seed /
  # hub creation) with the founding admin as creator. Idempotent.
  # #904 — ne rend JAMAIS un QG non actif. `find_or_create_by!(kind: "hq")` ne
  # regardait pas le statut : un QG corbeillé était retrouvé et rendu tel quel,
  # si bien que le hub restait sans QG vivant et que rien ne le réparait.
  #
  # Un QG non actif se RESTAURE plutôt qu'on en crée un autre : l'index unique
  # partiel `index_projects_single_hq_per_hub` n'est pas scopé sur le statut, un
  # second QG est donc impossible tant que le premier existe. C'est aussi le bon
  # geste — le QG corbeillé porte l'Agenda et le fil du hub, les recréer à vide
  # perdrait tout.
  #
  # Depuis #904 un QG ne peut plus être jeté ni archivé ; ce chemin ne sert donc
  # qu'aux hubs abîmés AVANT la garde. Il reste : la réparation doit survivre à
  # ce qui l'a rendue nécessaire.
  #
  # #1138 — LE QG NAÎT POINTABLE. Le QG est le projet où l'on enregistre les heures
  # qui ne concernent aucun projet en particulier ; le tiroir de pointage ne propose
  # que les projets dont `time_tracking_enabled` est vrai, et la colonne vaut `false`
  # par défaut. L'import legacy activait bien le drapeau sur l'ancien QG : l'intention
  # existait, elle n'avait pas survécu à la renaissance du QG. Le défaut vaut à la
  # NAISSANCE seulement — un QG retrouvé ou restauré n'est pas retouché, l'admin qui a
  # coupé le suivi du temps garde sa décision.
  def ensure_hq!(creator)
    existant = projects.find_by(kind: "hq")
    return existant.tap { |p| p.restore! unless p.status == "active" } if existant

    projects.create!(kind: "hq", name: "HQ", creator: creator, access: "all_access",
                     time_tracking_enabled: true)
  end

  def hq_project = projects.find_by(kind: "hq")

  # Bibliothèque du collectif (hors hub produit). Idempotent.
  def ensure_library!(creator) = Library.ensure_for!(self, creator: creator)

  def library = Library.find_by(hub_id: id)

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true
  validates :currency, presence: true
  validates :gift_voucher_discount_threshold, numericality: { only_integer: true, in: 2..GiftVoucherOrder::MAX_VOUCHERS }, allow_nil: true
  validates :gift_voucher_discount_percent, numericality: { only_integer: true, in: 0..50 }
  # #372 — tarif kilométrique du hub (cents/km, défaut 42 = 0,42 €, indexation légale
  # belge). Copié dans chaque note de frais à la soumission.
  validates :mileage_rate_cents, numericality: { only_integer: true, greater_than: 0 }

  def mileage_rate_euros = mileage_rate_cents.to_i / 100.0

  # Saisie FR en euros (« 0,42 ») → cents. Une saisie vide/invalide laisse la valeur
  # inchangée pour que la validation numérique la nomme plutôt que de la silencer.
  def mileage_rate_euros=(value)
    self.mileage_rate_cents = (BigDecimal(value.to_s.tr(",", ".").strip) * 100).round
  rescue ArgumentError, TypeError
    self.mileage_rate_cents = 0
  end

  before_validation :ensure_slug, on: :create

  # 2026-12-15 (Michael) : LE PALIER DE REMISE des commandes entreprises de
  # bons-cadeaux : `gift_voucher_discount_percent` % dès
  # `gift_voucher_discount_threshold` bons commandés. Sans seuil ou à 0 %, pas
  # de remise. Réglé dans Academy › Réglages › Bons-cadeaux.
  def gift_voucher_discount_for(count)
    threshold = gift_voucher_discount_threshold.to_i
    percent = gift_voucher_discount_percent.to_i
    threshold.positive? && percent.positive? && count.to_i >= threshold ? percent : 0
  end

  def gift_voucher_discount? = gift_voucher_discount_threshold.to_i.positive? && gift_voucher_discount_percent.to_i.positive?

  private

  # La bascule ne porte QUE sur des types basculables : un `palette` accepté ici
  # écrirait une ligne sans effet, que l'écran ne saurait pas retirer.
  def verifie_type_basculable!(kind)
    raise ArgumentError, "type d'outil inconnu" unless Tool::KINDS.include?(kind.to_s)
    raise ArgumentError, "type d'outil non basculable" unless Tool.togglable_kinds.include?(kind.to_s)
  end

  def ensure_slug
    self.slug = name.to_s.parameterize if slug.blank?
  end
end
