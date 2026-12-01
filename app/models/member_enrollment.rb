# ISC-207 — adhésion d'un membre à un hub. Source CANONIQUE de l'appartenance
# (distincte de Membership qui, lui, ouvre l'accès User à Projecto).
#
# Epic #355 (Phase 1) — porte le TYPE d'adhésion (adhérent/effectif) et son journal,
# et agrège les cotisations. La colonne `status` actif/inactif n'est PAS utilisée
# (notion abandonnée) : on raisonne « en ordre de cotisation » via `paid_through`.
class MemberEnrollment < ApplicationRecord
  STATUSES = %w[active inactive].freeze
  MEMBERSHIP_TYPES = %w[adherent effectif].freeze
  # Gouvernance (priorité 4) — la décision de sortie que le registre des membres
  # garde avec sa date (`left_on`) : CSA art. 9:3.
  LEAVE_REASONS = %w[demission reputee_demission exclusion deces].freeze

  belongs_to :member
  belongs_to :hub
  scope_regime :hub # ISC-204
  include BelongsToStructure # #405 — on adhère À UNE structure du hub

  has_many :membership_type_changes, dependent: :destroy
  has_many :membership_fees, dependent: :destroy
  has_many :effectif_requests, dependent: :destroy # P6 — demandes « devenir effectif »

  validates :member_id, uniqueness: { scope: :hub_id }
  validates :status, inclusion: { in: STATUSES }
  validates :membership_type, inclusion: { in: MEMBERSHIP_TYPES }
  validates :leave_reason, inclusion: { in: LEAVE_REASONS }, allow_nil: true
  validates :leave_reason, presence: true, if: -> { left_on && will_save_change_to_left_on? }
  normalizes :leave_reason, with: ->(reason) { reason.presence }

  # Les adhésions à une VRAIE association : jamais celles du hub produit
  # (`Hub#product?`), qui n'est pas une ASBL.
  scope :associatives, -> { joins(:hub).where.not(hubs: { slug: Hub::PRODUCT_SLUG }) }

  # Adhésion implicite qu'ouvre un accès à un hub (Membership, staff, backfill).
  # Idempotent ; ne fait rien sur le hub produit.
  def self.ensure_for!(member, hub_id)
    return if Hub.where(id: hub_id, slug: Hub::PRODUCT_SLUG).exists?
    find_or_create_by!(member: member, hub_id: hub_id) { |e| e.status = "active" }
  end

  # Journalise le type initial dès la création (effective_on = « membre depuis »,
  # à défaut la date du jour) — aucune adhésion sans première ligne de journal.
  after_create :journal_initial_type

  # Ajout MANUEL d'un membre (Administratio › Membres) : nom + email → Member global
  # (créé ou retrouvé) + adhésion dans le hub. Chemin unique de l'écran et de l'API
  # (parité 2026-10-05) ; lève `RecordInvalid` sur le Member OU l'adhésion, comme avant.
  def self.enroll!(hub:, email:, name:, membership_type:, joined_on: nil)
    member = Member.for_email!(email, name: name)
    hub.member_enrollments.create!(
      member: member,
      membership_type: membership_type,
      joined_on: joined_on.presence || Date.current
    )
  end

  # Compte utilisateur Terranova pour ce membre : même mécanique que l'invitation de
  # Paramètres > Personnes (mot de passe aléatoire + lien de connexion par email).
  # nil si le membre a DÉJÀ un compte (rien n'est touché). Partagé par l'écran
  # Membres et l'API (parité 2026-10-05).
  #
  # ISC-614 — période calme : ce chemin était le TROISIÈME créateur de compte et
  # le seul resté sans garde (les deux autres l'ont reçu avec la période calme).
  # Le compte se crée quand même — seul l'email se tait (`user.quiet_email?`).
  def create_user_account!
    return nil if member.user

    user = member.promote_to_user!(password: SecureRandom.hex(16))
    hub.memberships.find_or_create_by!(user: user) { |m| m.role = "member" }
    PasswordsMailer.reset(user, from_admin: true).deliver_later unless user.quiet_email?
    user
  end

  # P3 — la cotisation que « marquer la cotisation payée » solde : la plus ancienne
  # encore `pending`. nil s'il n'y en a pas.
  def next_pending_fee = membership_fees.pending.order(:starts_on).first

  # Change le type et journalise la transition à sa date effective (ex. date de l'AG
  # qui accepte un effectif). Chemin canonique de changement de type (P2/P6).
  def change_type!(new_type, effective_on: Date.current)
    transaction do
      update!(membership_type: new_type)
      membership_type_changes.create!(membership_type: new_type, effective_on: effective_on)
    end
  end

  # Type d'adhésion à une date donnée, reconstruit depuis le journal (dernière
  # transition dont la date effective précède ou égale `date`). nil avant la 1re.
  def membership_type_on(date)
    membership_type_changes
      .where(effective_on: ..date)
      .order(:effective_on, :id)
      .last&.membership_type
  end

  # « En ordre de cotisation jusqu'au » : plus grande date de fin parmi les
  # cotisations payées. nil si aucune cotisation payée.
  def paid_through
    membership_fees.where(status: "paid").maximum(:ends_on)
  end

  def in_good_standing?(on = Date.current)
    through = paid_through
    through.present? && through >= on
  end

  # La couverture qui court jusqu'à `paid_through` a-t-elle été RÉGLÉE par le membre,
  # ou seulement offerte ? `paid_through` mélange les deux à dessein (dans les deux cas
  # l'adhésion est en ordre), mais le renouvellement automatique, lui, doit trancher :
  # facturer 2027 à quelqu'un dont l'adhésion 2026 était un cadeau — typiquement les
  # 176 adhésions du backfill P6 — est une décision de campagne, pas un automatisme.
  # Voir #413. Une couverture mixte (offerte ET payée sur la même échéance) compte
  # comme payée : le membre a bien réglé quelque chose.
  def coverage_paid?
    through = paid_through
    return false if through.nil?

    membership_fees.any? do |fee|
      fee.paid? && fee.ends_on == through && MembershipFee::PAID_SOURCES.include?(fee.source)
    end
  end

  # L'inverse de `coverage_paid?` pour une adhésion EN ORDRE : la couverture qui
  # court n'a été qu'offerte. C'est la cible de la campagne de conversion (#413).
  def coverage_offered?
    paid_through.present? && !coverage_paid?
  end

  # Ouvre la cotisation `pending` de la période suivante + son Payment en ligne.
  # Période : contiguë à la couverture (paid_through + 1 j) si elle court encore,
  # sinon repart de `on`. Montant : barème valide au début de la nouvelle période,
  # pour le type ET la structure de l'adhésion (#405 — une demande ne mélange jamais
  # deux ASBL). Pas de barème → nil, jamais de cotisation sans montant.
  # Partagé par le renouvellement quotidien et la campagne de conversion (#413).
  def open_next_fee!(on: Date.current)
    starts_on = [ paid_through&.+(1.day), on ].compact.max
    ends_on = starts_on + 1.year - 1.day
    amount_cents = MembershipFeeRate.amount_for(hub: hub, membership_type: membership_type,
                                                on: starts_on, structure: structure)
    if amount_cents.nil?
      Rails.logger.warn("[MembershipRenewals] Pas de barème #{membership_type} au #{starts_on} (hub #{hub_id}, structure #{structure_id}) — adhésion ##{id} ignorée")
      return nil
    end

    ActiveRecord::Base.transaction do
      fee = membership_fees.create!(
        hub: hub, structure: structure, starts_on: starts_on, ends_on: ends_on,
        amount_cents: amount_cents, source: "paid_online", status: "pending"
      )
      Payment.create!(payable: fee, amount_cents: amount_cents, kind: "full", status: "pending")
      fee
    end
  end

  # Statut de cotisation affiché dans Administratio (P2) — dérivé, jamais stocké :
  #   :none    — aucune cotisation ;
  #   :offered — en ordre via une cotisation offerte (promotion contact, Academy) ;
  #   :current — en ordre via une cotisation payée (en ligne ou virement) ;
  #   :pending — une cotisation reste À RÉGLER (jamais couverte par un paiement) ;
  #   :overdue — a été en ordre par le passé, mais la couverture payée est échue.
  FEE_STATUSES = %w[current offered pending overdue none].freeze

  # Effectifs par statut de cotisation ({ "pending" => 3, … }). Le statut se
  # calcule en Ruby : un seul endroit pour les pastilles de la liste des membres
  # et les lignes de l'accueil d'Administratif, qui doivent dire le même nombre.
  # Accepte une relation ou des adhésions déjà chargées.
  def self.fee_status_counts(scope)
    scope = scope.includes(:membership_fees) if scope.respond_to?(:includes)
    scope.group_by { |e| e.fee_status.to_s }.transform_values(&:count)
  end

  def fee_status(on = Date.current)
    fees = membership_fees.to_a
    return :none if fees.empty?

    covering = fees.select { |f| f.status == "paid" && f.ends_on >= on }.max_by(&:ends_on)
    return (covering.source.start_with?("offered") ? :offered : :current) if covering

    # Pas de couverture payée : une cotisation à régler (pending) vaut « À régler »,
    # une couverture payée expirée vaut « Échue ».
    return :pending if fees.any? { |f| f.status == "pending" }

    :overdue
  end

  # P6 — les PÉRIODES effectif de cette adhésion, reconstruites du journal :
  # tableau de Ranges [début..fin] (fin = veille du changement suivant, ou nil si
  # le bloc court toujours). Consommé par My Semisto : un effectif voit les AG
  # dont la date tombe dans une de ses périodes.
  def effectif_periods
    periods = []
    current_start = nil
    membership_type_changes.order(:effective_on, :id).each do |change|
      if change.membership_type == "effectif"
        current_start ||= change.effective_on
      elsif current_start
        periods << (current_start..(change.effective_on - 1.day))
        current_start = nil
      end
    end
    periods << (current_start..) if current_start
    periods
  end

  def effectif_on?(date)
    effectif_periods.any? { |period| period.cover?(date) }
  end

  # « Effectif depuis » : date effective du début du bloc contigu de journal se
  # terminant sur le type courant `effectif`. nil si le membre n'est pas effectif.
  def effectif_since
    return nil unless membership_type == "effectif"

    date = nil
    membership_type_changes.order(:effective_on, :id).reverse_each do |change|
      break unless change.membership_type == "effectif"
      date = change.effective_on
    end
    date
  end

  private

  def journal_initial_type
    membership_type_changes.create!(membership_type: membership_type, effective_on: joined_on || created_at.to_date)
  end
end
