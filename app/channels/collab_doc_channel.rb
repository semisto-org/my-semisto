# ISC-1437→1442 (2026-09-21) — LE CANAL DU DOCUMENT CO-ÉDITÉ. Un abonnement par
# (client × sujet). Le serveur RELAIE et PERSISTE, il n'interprète rien : les
# charges utiles Yjs voyagent en base64 dans le JSON d'ActionCable.
#
# Trois messages montants :
#   • `update`    — une mise à jour Yjs locale : journalisée (`CollabDoc#append!`,
#                   qui lui donne son `seq`), puis rediffusée à TOUS les abonnés,
#                   émetteur compris — c'est ainsi qu'il apprend le `seq` de sa
#                   propre mise à jour et tient son compteur contigu ;
#   • `snapshot`  — l'instantané compacté d'un client, jusqu'au `seq` contigu
#                   qu'il a appliqué ; rien n'est rediffusé ;
#   • `awareness` — curseurs et présences (y-protocols/awareness) : relayés,
#                   jamais stockés.
#
# ── Deux frontières, et elles ne sont pas la même ────────────────────────────
# LIRE en direct = ouvrir la page (`Recording.openable_by`) : un membre du hub hors
# projet suit la note qui s'écrit, comme il lit la page. ÉCRIRE = pouvoir
# écrire le projet (`Project#writable_by?`, le même invariant que
# `ProjectWriteGuarded`) : ses `update`/`snapshot` sont ignorés, et l'écran le
# sait dès l'accueil (`readonly`). Un autre hub, un id forgé : rejet, sans rien
# apprendre — pas même l'existence de la réunion.
class CollabDocChannel < ApplicationCable::Channel
  # Les sujets qui SAVENT être co-édités. Un sujet hors liste est un id forgé.
  SUBJECTS = {
    "AgendaItem" => ->(id) { AgendaItem.find_by(id: id) },
    "Document" => ->(id) { Document.find_by(id: id) }
  }.freeze

  def subscribed
    subject = SUBJECTS[params[:subject_type].to_s]&.call(params[:subject_id])
    recording = recording_of(subject)
    return reject if subject.nil? || recording.nil? || !visible?(recording)
    return reject if subject.is_a?(AgendaItem) && subject.pause?

    @subject = subject
    @writable = writable?(recording)
    @doc = CollabDoc.for!(subject)
    @doc.reset_if_stale!(subject.note&.updated_at) if subject.is_a?(AgendaItem)
    stream_from stream_name

    boot = @doc.bootstrap
    transmit({
      type: "init",
      readonly: !@writable,
      state: boot[:state] && Base64.strict_encode64(boot[:state]),
      updates: boot[:updates].map { |seq, payload, client| [ seq, Base64.strict_encode64(payload), client ] },
      seq: boot[:seq],
      # ISC-1439 — l'HTML préexistant, et le droit de le semer : à UN client.
      seed: @writable && @doc.claim_seed!,
      html: seed_html
    })
  end

  def update(data)
    return unless @doc && @writable

    payload = decode(data["payload"]) or return
    row = @doc.append!(payload, client_id: data["client"].to_s.presence)
    ActionCable.server.broadcast(stream_name,
      { type: "update", seq: row.seq, payload: data["payload"], client: row.client_id })
  end

  def snapshot(data)
    return unless @doc && @writable

    state = decode(data["state"]) or return
    @doc.snapshot!(state, data["seq"])
  end

  def awareness(data)
    return unless @doc && data["payload"].present?

    ActionCable.server.broadcast(stream_name,
      { type: "awareness", payload: data["payload"], client: data["client"].to_s.presence })
  end

  private

  def stream_name = "collab_doc:#{@doc.id}"

  def recording_of(subject)
    case subject
    when AgendaItem then subject.schedule_entry&.recording
    when Document then subject.recording
    end
  end

  def writable?(recording)
    case recording.bucket
    when Library then Bibliotheque.peut_ecrire?(current_user, recording)
    else recording.bucket.writable_by?(current_user)
    end
  end

  # La même porte que la PAGE (`visible_recording!` → `Recording.openable_by`,
  # « pas de projet secret », #1170) : qui ouvre la page suit la note en direct.
  # Bibliothèque : les restrictions de dossier (VaultGroupGrant) s'appliquent.
  def visible?(recording)
    case recording.bucket
    when Library
      Bibliotheque.peut_voir?(current_user, recording)
    else
      hub = recording.bucket&.hub
      hub.present? && hub.memberships.exists?(user_id: current_user.id) &&
        Recording.openable_by(current_user, hub).exists?(recording.id)
    end
  end

  # L'HTML ActionText existant, pour le semis. Rendu en HTML brut : c'est le
  # client qui le parse dans son schéma (ProseMirror `DOMParser`).
  def seed_html
    case @subject
    when AgendaItem
      note = @subject.note
      note&.content? ? note.body.body.to_html : nil
    when Document
      body = @subject.body
      body&.body.present? ? body.body.to_html : nil
    end
  end

  def decode(b64)
    return nil if b64.blank?

    Base64.strict_decode64(b64)
  rescue ArgumentError
    nil
  end
end
