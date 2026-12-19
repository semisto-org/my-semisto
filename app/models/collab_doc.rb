# ISC-1437→1442 (2026-09-21) — LE DOCUMENT CO-ÉDITÉ (Yjs) d'un sujet.
#
# ── Ce que le serveur sait, et ce qu'il ne sait pas ──────────────────────────
# Il ne DÉCODE jamais Yjs (anti-claim : pas de gem native). Il tient deux
# choses : un instantané opaque (`state`, encodé par un client) et le journal
# des mises à jour reçues après cet instantané, numérotées par document. C'est
# assez pour qu'un client qui arrive rejoigne tout le monde : il applique
# `state`, puis les mises à jour dans l'ordre — Yjs est idempotent, une mise à
# jour déjà contenue dans l'instantané ne fait rien.
#
# ── Pourquoi un `seq` PAR DOCUMENT, attribué sous verrou ───────────────────
# La compaction supprime les mises à jour que l'instantané contient. Un client
# ne peut affirmer « j'ai tout jusqu'à N » que si N est CONTIGU : ActionCable
# ne garantit pas l'ordre d'arrivée de deux mises à jour concurrentes, et avec
# des ids globaux à trous un client ne saurait pas s'il lui manque quelque
# chose. Avec un compteur par document sans trou, « j'ai appliqué 1..N » se
# vérifie chez le client, et le serveur ne supprime que ≤ N.
class CollabDoc < ApplicationRecord
  belongs_to :subject, polymorphic: true
  has_many :updates, class_name: "CollabUpdate", dependent: :delete_all

  # Un semeur désigné qui ne sème pas (onglet fermé entre-temps) ne doit pas
  # condamner la note : passé ce délai, un autre abonné peut être désigné.
  SEED_GRACE = 15.seconds

  def self.for!(subject)
    find_or_create_by!(subject: subject)
  rescue ActiveRecord::RecordNotUnique
    retry
  end

  # Le journal ajoute une mise à jour et lui donne son numéro, sous verrou de
  # ligne : deux clients qui écrivent en même temps reçoivent deux numéros
  # distincts et consécutifs.
  def append!(payload, client_id: nil)
    with_lock do
      seq = last_seq + 1
      update_columns(last_seq: seq, updated_at: Time.current)
      updates.create!(seq: seq, payload: payload, client_id: client_id)
    end
  end

  # L'instantané d'un client qui a appliqué TOUT jusqu'à `seq` (contigu). On
  # n'accepte qu'un instantané qui avance : un client en retard qui compacte
  # après un autre plus avancé écraserait un état plus riche par un plus pauvre.
  def snapshot!(state, seq)
    with_lock do
      seq = seq.to_i
      next false if seq <= state_seq || seq > last_seq

      update_columns(state: state, state_seq: seq, updated_at: Time.current)
      updates.where(seq: ..seq).delete_all
      true
    end
  end

  # Ce qu'un client reçoit en arrivant : l'instantané, les mises à jour qui le
  # suivent (dans l'ordre), et le dernier numéro connu.
  def bootstrap
    pending = updates.where("seq > ?", state_seq).order(:seq).pluck(:seq, :payload, :client_id)
    {
      state: state,
      updates: pending,
      seq: last_seq
    }
  end

  # ISC-1439 — « personne n'a encore rien écrit dans le document Yjs » : c'est
  # dans ce seul cas que l'HTML ActionText préexistant doit être semé.
  def empty? = state.nil? && last_seq.zero?

  # The HTML copy was written by another door (an API or MCP client, or the
  # v2 meeting editor before it co-edited, 2026-12-15 to 12-19) well after the
  # last co-edit: the document is stale, so it is emptied and seeded again from
  # that HTML. A co-editor's own HTML saves land seconds after its updates,
  # never STALE_AFTER later.
  STALE_AFTER = 1.minute

  def reset_if_stale!(html_updated_at)
    return false if html_updated_at.nil? || empty? || html_updated_at <= updated_at + STALE_AFTER

    with_lock do
      updates.delete_all
      update_columns(state: nil, state_seq: 0, last_seq: 0, seeded_at: nil, updated_at: Time.current)
    end
    true
  end

  # Désigne CE demandeur comme semeur si le document est vide et qu'aucun
  # semeur récent n'a été désigné. Atomique : l'`update_all` conditionnel ne
  # touche qu'une ligne, et seul celui qui l'a touchée sème.
  def claim_seed!
    return false unless empty?

    touched = self.class.where(id: id, state: nil, last_seq: 0)
                  .where("seeded_at IS NULL OR seeded_at < ?", SEED_GRACE.ago)
                  .update_all(seeded_at: Time.current)
    touched == 1
  end
end
