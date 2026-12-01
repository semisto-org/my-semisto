# T7 Réunions (ISC-824/825, #997) — UNE VOIX du transcript, et la personne
# derrière. Le pont entre l'étiquette que produit la machine (`speaker_0`, un
# prénom écrit par MacWhisper) et un compte du hub.
#
# ── Le geste humain reste le geste final (D16) ───────────────────────────────
# La reconnaissance PROPOSE (`recognized`, `similarity`, badge « reconnue ») ;
# l'humain DISPOSE (`attribuer!`), et sa confirmation ENRICHIT l'empreinte du
# hub. Une reconnaissance fausse se répare donc toute seule : la correction est
# elle-même l'enrôlement.
#
# La garde est AU MODÈLE (règle spine) : on n'attribue une voix qu'à un HUMAIN
# DU HUB qui porte la réunion — un id forgé, pris dans un autre hub ou pointant
# Nova, ne franchit pas la porte, quelle que soit celle qu'on emprunte.
#
# ── Deux sortes de personnes derrière une voix (#1110, ISC-1021) ─────────────
# Une réunion sur trois chez Semisto a un invité extérieur, qui n'a pas de
# compte. Sa voix restait « Voix C » pour toujours — y compris dans le compte
# rendu que Nova rédige à partir de `to_text`. Une voix se pose donc sur un
# `User` OU sur un `Contact` du hub (lentille Contacto, `kind: "person"`), et
# jamais sur les deux : l'invariant est écrit en Ruby ET en base
# (`num_nonnulls(user_id, contact_id) <= 1`).
#
# Pourquoi un Contact et pas une chaîne de caractères : le nom est le même que
# partout ailleurs dans l'application, la personne reste identifiable d'une
# réunion à l'autre, et le jour où elle devient membre (`promote_to_member!`)
# le lien existe déjà.
class MeetingTranscriptSpeaker < ApplicationRecord
  # Le refus NOMMÉ, traduit en 422 `not_a_participant` par l'API et l'écran.
  class NotAParticipant < StandardError; end

  # #1110 — LA FORME D'UNE DÉSIGNATION, sur le fil comme en console.
  # « user:12 » / « contact:7 », et un entier nu vaut « user » — les envois
  # d'avant (l'API, les scripts, `voices[<id>] = <user_id>`) continuent de
  # passer par la même porte sans être réécrits.
  DESIGNATION = /\A(user|contact):(\d+)\z/
  INVALIDE = :invalide

  belongs_to :meeting_transcript
  belongs_to :user, optional: true
  # #1110 (ISC-1021) — la personne SANS compte. Une fusion de doublons (#29)
  # réassigne les voix du perdant ; la clé étrangère `on_delete: :nullify` est
  # le filet pour tout ce qui détruirait un contact autrement.
  belongs_to :contact, optional: true

  validates :label, presence: true
  validate :une_seule_designation
  validate :contact_recevable, if: -> { contact_id.present? }

  # ISC-1024 — L'EMPREINTE VOCALE RESTE AUX UTILISATEURS, et le badge suit.
  # `VoicePrint` est scellée au couple utilisateur/hub (D16) ; une voix posée sur
  # un contact ne peut donc pas avoir été « reconnue », et l'écran ne doit jamais
  # afficher ce badge-là sur elle. Plutôt qu'une garde dans deux vues, l'état
  # impossible est rendu INATTEIGNABLE ici.
  before_save { self.recognized = false if contact_id.present? }

  delegate :schedule_entry, :hub, to: :meeting_transcript

  # Le libellé de gauche dans la modale : « Voix A », « Voix B »… pour ce que la
  # machine a diarisé (les étiquettes brutes d'un diariseur ne disent rien à un
  # humain), l'étiquette telle quelle pour un transcript déposé (MacWhisper y
  # écrit souvent déjà un prénom, et le réécrire perdrait de l'information).
  def voice_label
    return label unless meeting_transcript.from_server?

    lettre = ("A".."Z").to_a[position] || (position + 1).to_s
    I18n.t("meeting_transcript.voix_label", lettre: lettre)
  end

  # Le nom rendu dans le transcript : la personne quand la voix est attribuée,
  # l'étiquette de la voix sinon.
  #
  # #1110 (ISC-1022) — C'EST ICI, ET NULLE PART AILLEURS, qu'on tranche entre un
  # utilisateur et un contact. `resolved_lines`, `to_text` (la matière que Nova
  # lit), l'API et le compteur passent tous par cette méthode : aucun de ces
  # chemins n'apprend à distinguer les deux, et le jour où une troisième sorte
  # de personne apparaît, il y a UN endroit à changer.
  # #1176 (ISC-1104) — le nom d'une VOIX est de la prose, pas une entrée de
  # liste : « Coralie Haddadi : De mon côté… ». Le côté utilisateur rend déjà un
  # prénom nu (#1063) ; crier le patronyme d'un seul côté rendrait le transcript
  # incohérent avec lui-même, et ce texte part aussi dans le prompt de Nova.
  def display_name = user&.display_name || contact&.nom_civil || voice_label

  # #1109 (ISC-1016) — les répliques qu'on montre pour RECONNAÎTRE cette voix.
  # La colonne `excerpt` garde son unique vignette (la pastille, l'API) ; la
  # page d'attribution, elle, demande plusieurs répliques réparties et longues,
  # et c'est le transcript qui sait les choisir — il a les lignes.
  def extraits(limite: MeetingTranscript::EXCERPTS_PER_VOICE)
    meeting_transcript.extraits_pour(label, limite: limite)
  end

  # La personne derrière la voix, quelle que soit sa sorte — `nil` si la voix
  # n'est pas attribuée.
  def designee = user || contact

  def attributed? = user_id.present? || contact_id.present?
  def confirmed? = confirmed_at.present?

  # L'ATTRIBUTION (ISC-824, #1110) — LA porte : écran, API et console passent
  # ici. `nil` détache la voix (on s'est trompé de personne) sans rien enrôler.
  #
  # La désignation est « user:12 », « contact:7 », ou un entier nu (un
  # utilisateur, forme d'avant). Tout le reste est un refus NOMMÉ — un « 7abc »
  # ou un « contact:0 » forgés ne tombent pas silencieusement dans le détachement.
  def attribuer!(designation)
    cible = self.class.designation_de(designation)

    if cible.nil?
      update!(user: nil, contact: nil, confirmed_at: nil, recognized: false, similarity: nil)
      return nil
    end
    raise NotAParticipant if cible == INVALIDE

    sorte, id = cible
    sorte == :contact ? attribuer_contact!(id) : attribuer_utilisateur!(id)
  end

  # La désignation LUE, une fois. `nil` = détacher, `INVALIDE` = refuser,
  # `[:user | :contact, id]` sinon.
  def self.designation_de(valeur)
    brut = valeur.to_s.strip
    return nil if brut.blank?

    if (trouve = brut.match(DESIGNATION))
      id = trouve[2].to_i
      id.positive? ? [ trouve[1].to_sym, id ] : INVALIDE
    elsif brut.match?(/\A\d+\z/)
      brut.to_i.positive? ? [ :user, brut.to_i ] : INVALIDE
    else
      INVALIDE
    end
  end

  # La PRÉ-ATTRIBUTION (ISC-825) : la reconnaissance propose, sans confirmer.
  # Bornée aux candidats de la réunion et aux empreintes DU HUB (D16). Ne touche
  # jamais une voix qu'un humain a déjà tranchée.
  def pre_attribuer!(among: nil)
    return nil if embedding.blank? || confirmed? || attributed?

    trouvee = VoicePrint.recognize(embedding, hub: hub, among: among)
    return nil if trouvee.nil?

    personne, score = trouvee
    update!(user: personne, recognized: true, similarity: score)
    personne
  end

  private

  # Une attribution confirmée enrôle l'empreinte quand il y en a une (D16) ;
  # sans empreinte — transcript déposé à la main — l'attribution vaut quand
  # même, elle ne nourrit simplement rien.
  def attribuer_utilisateur!(id)
    personne = recevable(id)
    raise NotAParticipant if personne.nil?

    update!(user: personne, contact: nil, confirmed_at: Time.current)
    # ISC-1024 — l'enrôlement est RÉSERVÉ aux utilisateurs, et c'est une
    # décision, pas un oubli : `VoicePrint` est scellée au couple
    # utilisateur/hub (D16), et ouvrir la biométrie aux contacts — des gens qui
    # n'ont pas de compte, donc pas de réglage, pas de consentement outillé —
    # mérite d'être posé à Michael plutôt que pris en passant. Une voix de
    # contact ne nourrit donc rien et n'est jamais reconnue.
    VoicePrint.enroll!(user: personne, hub: hub, embedding: embedding) if embedding.present?
    personne
  end

  # ISC-1021 — la même porte, pour les personnes sans compte : un contact DU HUB
  # qui porte la réunion, et une PERSONNE (une organisation ne parle pas). Un
  # `contact_id` forgé, pris ailleurs, ou pointant une organisation, est refusé
  # ici — donc par l'écran, par l'API et par la console à la fois.
  def attribuer_contact!(id)
    personne = recevable_contact(id)
    raise NotAParticipant if personne.nil?

    update!(user: nil, contact: personne, confirmed_at: Time.current,
            recognized: false, similarity: nil)
    personne
  end

  # #876, même porte que l'ODJ et le relevé d'actions : un HUMAIN DU HUB qui
  # porte l'événement, jamais la liste que l'écran a bien voulu proposer.
  def recevable(user_id)
    id = schedule_entry.designatable_ids([ user_id ]).first
    id && User.find_by(id: id)
  end

  def recevable_contact(contact_id)
    hub&.contacts&.people&.find_by(id: contact_id)
  end

  # L'invariant, en Ruby — la contrainte `transcript_speakers_une_seule_designation`
  # dit la même chose en base. Les deux, parce qu'une validation se saute
  # (`update_column`, un import) et qu'une contrainte ne rend pas de message.
  def une_seule_designation
    return if user_id.blank? || contact_id.blank?

    errors.add(:contact_id, :une_seule_designation)
  end

  def contact_recevable
    return if contact && hub && contact.hub_id == hub.id && contact.person?

    errors.add(:contact_id, :hors_hub)
  end
end
