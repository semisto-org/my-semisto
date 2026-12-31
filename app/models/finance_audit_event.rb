require "digest"

# Administratio — UNE LIGNE DU JOURNAL DES PIÈCES (audit comptable 2026-10-20,
# priorité 1 « inaltérabilité »).
#
# Chaque geste sur une pièce comptable (dépense, recette, mouvement de banque ou
# de caisse) y laisse une ligne : qui, quand, par quel chemin (écran, API,
# système), quoi (création, modification, justificatif ajouté ou retiré,
# suppression) et ce qui a changé, valeur avant → valeur après. Une suppression y
# garde la pièce ENTIÈRE et le motif donné : le numéro de pièce qui manque dans
# la séquence s'explique ici.
#
# Ajout seul, comme le grand livre Semos : une ligne enregistrée est en lecture
# seule et ne se détruit pas. Les lignes d'un hub sont CHAÎNÉES (empreinte
# SHA-256 de la précédente) : réécrire une ligne directement en base casse la
# chaîne, et `verify_chain` dit où. Elles ne s'écrivent que par `record!`, qui
# verrouille la séquence du hub.
class FinanceAuditEvent < ApplicationRecord
  GENESIS_HASH = ("0" * 64).freeze
  ACTIONS = %w[created updated document_added document_removed deleted closed reopened].freeze
  SOURCES = %w[ui api system].freeze
  # Ce qui ne dit rien de la pièce : horodatages et miroirs recalculés.
  IGNORED_ATTRIBUTES = %w[id created_at updated_at hub_id].freeze

  belongs_to :hub
  scope_regime :hub
  belongs_to :structure, optional: true
  belongs_to :user, optional: true

  validates :action, inclusion: { in: ACTIONS }
  validates :source, inclusion: { in: SOURCES }
  validates :auditable_type, :auditable_id, :sequence, :prev_hash, :entry_hash, presence: true

  before_destroy { raise ActiveRecord::ReadOnlyRecord, I18n.t("finance_audit.errors.immutable") }

  scope :chronological, -> { order(:sequence) }
  scope :for_record, ->(record) { where(auditable_type: record.class.name, auditable_id: record.id) }

  def readonly? = persisted? || super

  # Les lignes du hub que `user` peut lire. Le journal ne montre jamais plus
  # que l'écran : une note de kilométrage n'est visible que de son auteur (et
  # des admins du hub, `MileageClaim.visible_to`), ses lignes de même. Une note
  # supprimée n'existe plus : c'est l'auteur gardé dans l'instantané de sa
  # suppression qui décide, pour toutes ses lignes.
  def self.visible_to(user, hub)
    scope = where(hub_id: hub.id)
    return scope if hub.memberships.exists?(user_id: user.id, role: "admin")
    notes = scope.where(auditable_type: "MileageClaim")
    deleted = notes.where(action: "deleted").where("snapshot ->> 'user_id' = ?", user.id.to_s).select(:auditable_id)
    scope.where.not(auditable_type: "MileageClaim")
      .or(notes.where(auditable_id: MileageClaim.visible_to(user, hub).select(:id)))
      .or(notes.where(auditable_id: deleted))
  end

  # Écrit une ligne pour `record`. Appelé DANS la transaction du geste : si le
  # geste échoue, la ligne disparaît avec lui ; si la ligne ne peut pas s'écrire,
  # le geste échoue — une pièce ne bouge jamais sans laisser de trace.
  def self.record!(record, action, changeset: {}, snapshot: nil, reason: nil, actor_name: nil)
    hub_id = record.journal_hub_id
    user = Current.user
    transaction do
      # Une séquence par hub, sans trou ni doublon même sous écritures concurrentes.
      connection.execute("SELECT pg_advisory_xact_lock(hashtext(#{connection.quote("finance_audit:#{hub_id}")}))")
      last = where(hub_id: hub_id).order(sequence: :desc).first
      event = new(
        hub_id: hub_id, structure_id: record.journal_structure_id,
        auditable_type: record.class.name, auditable_id: record.id,
        piece_reference: (record.piece_reference if record.respond_to?(:piece_reference)),
        action: action, changeset: changeset, snapshot: snapshot, reason: reason.presence,
        user_id: user&.id, actor_name: actor_name.presence || actor_label(user),
        source: current_source, sequence: (last&.sequence || 0) + 1,
        prev_hash: last&.entry_hash || GENESIS_HASH, created_at: Time.current
      )
      event.entry_hash = event.compute_hash
      event.save!
      event
    end
  end

  # Les écarts entre `attributes` avant et après, en { champ => [avant, après] },
  # sans le bruit (horodatages, identifiants techniques).
  def self.changeset_from(saved_changes)
    saved_changes.except(*IGNORED_ATTRIBUTES).transform_values { |pair| pair.map { |v| serialize_value(v) } }
  end

  def self.serialize_value(value)
    case value
    when Date, Time, ActiveSupport::TimeWithZone then value.iso8601
    when BigDecimal then value.to_s("F")
    else value
    end
  end

  # D'où vient le geste : une session web (écran), un jeton d'API, ou rien (job,
  # import, console).
  def self.current_source
    return "ui" if Current.session
    return "api" if Current.user
    "system"
  end

  def self.actor_label(user)
    return if user.nil?
    name = user.full_name
    # ISC-239 — pendant une impersonation, l'acteur réel est le superadmin.
    real = Current.impersonation&.superadmin if Current.impersonation&.open?
    real && real != user ? I18n.t("finance_audit.impersonated", real: real.full_name, user: name) : name
  end

  # Vérifie la chaîne du hub. Renvoie nil si elle est intacte, sinon la première
  # ligne fautive (empreinte recalculée différente, ou maillon manquant).
  def self.verify_chain(hub)
    prev = GENESIS_HASH
    expected_sequence = 1
    where(hub_id: hub.id).chronological.find_each(order: :asc) do |event|
      return event if event.sequence != expected_sequence || event.prev_hash != prev || event.entry_hash != event.compute_hash
      prev = event.entry_hash
      expected_sequence += 1
    end
    nil
  end

  # L'empreinte que cette ligne DEVRAIT porter, recalculée depuis ses champs.
  # `user_id` en est exclu (comme l'auteur d'une écriture Semos) : la fusion de
  # deux comptes le réécrit ; le nom recopié dans `actor_name`, lui, est couvert.
  def compute_hash
    payload = [
      sequence, prev_hash, hub_id, structure_id, auditable_type, auditable_id, piece_reference,
      action, canonical_json(changeset || {}), canonical_json(snapshot), reason, actor_name,
      source, created_at&.utc&.iso8601(6)
    ].map { |v| v.nil? ? "" : v.to_s.dup.force_encoding(Encoding::UTF_8) }.join("|") # les octets, quel que soit l'encodage annoncé
    Digest::SHA256.hexdigest(payload)
  end

  private

  def canonical_json(value)
    case value
    when Hash
      h = value.transform_keys(&:to_s)
      "{" + h.keys.sort.map { |k| "#{k.to_json}:#{canonical_json(h[k])}" }.join(",") + "}"
    when Array then "[" + value.map { |v| canonical_json(v) }.join(",") + "]"
    else value.to_json
    end
  end
end
