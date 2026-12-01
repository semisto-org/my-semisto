require "bigdecimal"
require "bigdecimal/util"

module Nursery
  # P.1 — une COMMANDE pépinière : une DEMANDE DE RÉSERVATION, paiement sur place au
  # retrait (aucun paiement en ligne — invariant legacy §1). Hub-scopée (Nurserio,
  # exclue de l'API polymorphe — registre ISC-224).
  #
  # Amélioration 2026 (§2.1) : l'acheteur EST un Member authentifié quand il commande
  # via le portail (member_id + is_member) ; `member_id` reste NULLABLE pour l'import
  # legacy anonyme (snapshot nom/email/tél conservé). Standard seul exposé en v1 (§4 Q2).
  #
  # ── Machine d'états GARDÉE au niveau modèle (invariant §1 + amélioration §2.3) ──
  # new → processing → ready → picked_up, + cancelled DEPUIS new/processing UNIQUEMENT.
  # Toute autre transition = erreur de validation (le legacy acceptait n'importe quel
  # saut, seule l'UI masquait). Le stock n'est réservé qu'au passage en `processing` ;
  # `picked_up` consomme le réservé, `cancel` le libère.
  class Order < ApplicationRecord
    self.table_name = "nursery_orders"

    STATUSES     = %w[new processing ready picked_up cancelled].freeze
    PRICE_LEVELS = %w[solidaire standard soutien].freeze # Standard seul exposé v1
    # Transitions LÉGALES par état de départ (invariant §1) — la seule vérité.
    LEGAL_TRANSITIONS = {
      "new"        => %w[processing cancelled],
      "processing" => %w[ready cancelled],
      "ready"      => %w[picked_up],
      "picked_up"  => [],
      "cancelled"  => []
    }.freeze

    # Résultat d'un `process!` : la réservation partielle est NON SILENCIEUSE — les
    # lignes non servables (stock insuffisant) sont exposées, jamais découvertes au
    # retrait (amélioration §2.3). Structure de résultat, pas une exception bloquante.
    ProcessResult = Struct.new(:order, :reserved_lines, :unservable_lines, keyword_init: true) do
      def fully_reserved? = unservable_lines.empty?
      def partial?        = unservable_lines.any? && reserved_lines.any?
      def none_reserved?  = reserved_lines.empty?
    end

    belongs_to :hub
    belongs_to :member, optional: true # nullable — import legacy anonyme
    belongs_to :pickup_site, class_name: "Nursery::Site", optional: true
    scope_regime :hub # ISC-204
    has_many :order_lines, class_name: "Nursery::OrderLine", inverse_of: :order, dependent: :destroy

    before_validation :assign_order_number, on: :create
    validates :order_number, presence: true, uniqueness: { scope: :hub_id }
    validates :status, inclusion: { in: STATUSES }
    validates :price_level, inclusion: { in: PRICE_LEVELS }
    validate :status_transition_is_legal, if: -> { persisted? && status_changed? }

    scope :recent, -> { order(created_at: :desc, id: :desc) }
    scope :with_status, ->(s) { where(status: s) if s.present? }
    scope :active, -> { where.not(status: %w[picked_up cancelled]) }

    STATUSES.each do |s|
      define_method("#{s.tr('-', '_')}?") { status == s }
    end

    # ── Transitions transactionnelles (bang → l'illégalité remonte en RecordInvalid) ──

    # new → processing. Réserve le stock ligne par ligne ; une ligne dont le lot n'a
    # pas assez de disponible est RÉSERVÉE À 0 et REMONTÉE comme non servable (jamais
    # silencieuse). Pose `prepared_at`.
    def process!(now: Time.current)
      result = nil
      transaction do
        update!(status: "processing", prepared_at: now) # légalité enforced ici (new→processing)
        reserved = []
        unservable = []
        order_lines.includes(:stock_batch).each do |line|
          if line.reserve_from_batch!
            reserved << line
          else
            unservable << line
          end
        end
        result = ProcessResult.new(order: self, reserved_lines: reserved, unservable_lines: unservable)
      end
      result
    end

    # processing → ready. Pose `ready_at` et notifie le client (email non bloquant).
    def ready!(now: Time.current)
      transaction do
        update!(status: "ready", ready_at: now)
        notify_ready
      end
      true
    end

    # ready → picked_up. Consomme le réservé (le disponible a déjà été décrémenté au
    # `process!`) ; pose `picked_up_at`.
    def pick_up!(now: Time.current)
      transaction do
        update!(status: "picked_up", picked_up_at: now)
        order_lines.includes(:stock_batch).each(&:consume_reservation!)
      end
      true
    end

    # new/processing → cancelled. Libère tout stock réservé (no-op si rien réservé).
    def cancel!
      transaction do
        update!(status: "cancelled")
        order_lines.includes(:stock_batch).each(&:release_reservation!)
      end
      true
    end

    # Recalcule les totaux (€ et Semos) depuis les lignes. Bypass callbacks/validations
    # (dérivé pur, aucune transition d'état concernée).
    def recalculate!
      update_columns(
        subtotal_cents: order_lines.sum(:total_cents),
        total_cents:    order_lines.sum(:total_cents),
        subtotal_semos: order_lines.sum(:total_semos),
        total_semos:    order_lines.sum(:total_semos)
      )
    end

    def total_euros = total_cents / 100.0
    def subtotal_euros = subtotal_cents / 100.0
    # Une commande touche plusieurs pépinières (badge « Multi » côté gestion).
    def multi_site? = order_lines.map(&:site_id).uniq.size > 1

    private

    # PEP-{année}-{NNNN}, séquence par HUB × année, sûre en concurrence : un verrou
    # consultatif transactionnel sérialise l'attribution (relâché au commit du save),
    # et l'index unique [hub_id, order_number] est le garde-fou ultime. Les numéros
    # legacy sont préservés tels quels (fournis en amont → non regénérés).
    def assign_order_number
      return if order_number.present? || hub_id.nil?
      self.order_number = self.class.next_order_number(hub_id, order_year)
    end

    def order_year = (desired_pickup_on || created_at || Time.current).year

    def self.next_order_number(hub_id, year)
      prefix = "PEP-#{year}-"
      lock_key = "nursery_order_number:#{hub_id}:#{year}".hash
      connection.execute("SELECT pg_advisory_xact_lock(#{lock_key.to_i})")
      last = where(hub_id: hub_id).where("order_number LIKE ?", "#{prefix}%")
               .pluck(:order_number)
               .map { |n| n.delete_prefix(prefix).to_i }.max.to_i
      format("%s%04d", prefix, last + 1)
    end

    def status_transition_is_legal
      from, to = status_change
      return if from.nil?
      return if LEGAL_TRANSITIONS.fetch(from, []).include?(to)

      errors.add(:status, I18n.t("nurserio.order.err_illegal_transition",
        from: from, to: to, default: "transition d'état interdite (%{from} → %{to})"))
    end

    def notify_ready
      return if customer_email.blank?
      NurserioMailer.ready(self).deliver_later
    end
  end
end
