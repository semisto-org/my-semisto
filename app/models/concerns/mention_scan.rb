# Le SCAN de @mentions des chats hors-spine (pings, campfire) — un seul
# vocabulaire de citation dans l'app (it. 5 loop ; extrait de PingMessage,
# ISC-65, où il est né). L'includeur fournit :
#   - `mentionable_users` : la pièce fermée — qui PEUT être cité (participants
#     d'un ping, membres du projet d'un salon) ; citer quelqu'un du dehors n'a
#     pas de destinataire et fuiterait l'existence de la conversation ;
#   - une association `mentions` (polymorphe `as: :mentionable`) ;
#   - `creator_id` (l'auto-citation ne compte jamais) ;
#   - `mention_scan_hub` (#798) : le hub où chercher les GROUPES cités. `nil`
#     désactive simplement l'expansion de groupe — un includeur sans hub cite
#     toujours les personnes.
# Le texte scanné est `mention_scan_text` — le corps par défaut, le texte PLAT
# d'une ligne riche chez qui en porte.
module MentionScan
  extend ActiveSupport::Concern

  # Les utilisateurs effectivement cités dans le corps — personnes ET membres des
  # GROUPES cités (#798). Le nom d'affichage est testé avant le prénom :
  # « @Marie Dupont » ne doit pas matcher une autre Marie.
  #
  # `uniq` : quelqu'un cité personnellement ET via son groupe reste UNE personne
  # citée. Sans lui, `sync_mentions` créerait deux `Mention`, donc deux
  # notifications pour un seul message.
  def mentioned_users
    text = mention_scan_text
    return [] unless text.include?("@")

    audience = mentionable_users.to_a
    (mentioned_people(text, audience) + mentioned_group_members(text, audience)).uniq
  end

  # #798 — les GROUPES cités dans ce corps, ceux qui ont au moins un destinataire
  # dans la pièce. Le surlignage les lit : sans eux, « @jardin-foret » notifiait
  # trois personnes en s'affichant comme du texte ordinaire.
  def mentioned_groups
    text = mention_scan_text
    hub = mention_scan_hub
    return [] unless hub && text.include?("@")

    MentionParser.new(hub: hub, text: text, audience: mentionable_users.to_a).groups
  end

  # Recalcul complet plutôt qu'incrémental : le corps est la source de vérité,
  # et une édition doit pouvoir retirer une mention aussi bien qu'en ajouter une.
  def sync_mentions
    return if creator_id.blank?

    wanted = mentioned_users.reject { |u| u.id == creator_id }.map(&:id).uniq
    current = mentions.pluck(:mentioned_user_id)

    mentions.where(mentioned_user_id: current - wanted).destroy_all
    (wanted - current).each do |user_id|
      mentions.create!(mentioned_user_id: user_id, mentioner_id: creator_id)
    end
  end

  private

  def mention_scan_text = body.to_s

  # Le hub où chercher les groupes. `nil` par défaut : un includeur qui n'en
  # fournit pas garde exactement le comportement d'avant #798.
  def mention_scan_hub = nil

  def mentioned_people(text, audience)
    audience.select { |user| mention_handles(user).any? { |h| text.match?(mention_pattern(h)) } }
  end

  # #798 — « @jardin-foret » cite le GROUPE : tous ses membres présents dans la
  # pièce. Bornée à `mentionable_users`, comme sur la spine : citer un groupe
  # n'ouvre la conversation à personne, ça ne fait que prévenir ceux qui
  # pouvaient déjà la voir. Dans un ping, cela veut dire ses PARTICIPANTS — un
  # ping est une pièce fermée, et un groupe cité ne l'élargit pas.
  #
  # La règle d'expansion est celle de la spine, appelée et non recopiée
  # (`MentionParser#group_users`) : deux copies auraient divergé au premier
  # groupe renommé.
  def mentioned_group_members(text, audience)
    hub = mention_scan_hub
    return [] unless hub

    MentionParser.new(hub: hub, text: text, audience: audience).group_users
  end

  # Handles reconnus pour un utilisateur, du plus spécifique au plus court :
  # nom complet, puis prénom. L'email sert de filet quand l'utilisateur n'a pas
  # encore de nom (invité qui n'a pas fini son inscription).
  def mention_handles(user)
    name = user.composed_name.to_s # #1063 — le nom complet se compose désormais
    handles = []
    handles << name if name.present?
    handles << name.split.first if name.include?(" ")
    handles << user.email_address.split("@").first if name.blank?
    handles.compact_blank.uniq
  end

  # `@handle` suivi d'une frontière — pour que « @Marie » ne matche pas « @Mariette ».
  def mention_pattern(handle) = /(?<![\w@])@#{Regexp.escape(handle)}(?![\w'-])/i
end
