# v2 : la Messagerie telle que l'app React la lit (`Api::V1::MyMessagingController`).
#
# Cet objet ne range rien et ne décide d'aucun accès : la colonne est celle de
# `Messagerie` (mêmes sections, mêmes non-lus, même sourdine), le fil est celui
# du panneau v1 (`dans_le_flux`, les trente dernières lignes ou plus quand le
# trait « Nouveaux messages » est plus haut, puis l'historique par pages). Il
# met seulement en JSON ce que l'écran v1 met en HTML.
class Messagerie::PourLApi
  PREMIER_ECRAN = MessagerieController::FIRST_LINES
  PAGE_ANCIENNE = MessagerieController::OLDER_PAGE

  def initialize(user:, hub:)
    @user = user
    @hub = hub
  end

  # La colonne de gauche, dans l'ordre de la v1 : non lus, favoris, QG,
  # dossiers, autres canaux, messages directs.
  def sommaire
    m = Messagerie.new(user: @user, hub: @hub)
    qg = m.qg
    {
      hub: { id: @hub.id, name: @hub.name },
      non_lus: m.non_lus.map { |l| l.is_a?(Messagerie::Canal) ? canal(l) : direct(l) },
      favoris: m.favoris.map { |c| canal(c) },
      qg: qg && { titre: qg.titre, canaux: qg.canaux.map { |c| canal(c, court: true) } },
      sections: m.sections.map do |s|
        { cle: s.cle, titre: s.titre, couleur: (s.dossier && couleur_du_dossier(s.dossier)), canaux: s.canaux.map { |c| canal(c) } }
      end,
      directs: m.directs_lus.map { |d| direct(d) },
      aucun_canal: m.canaux.empty?,
      aucun_direct: m.directs.empty?,
      gardes_a_traiter: m.gardes_a_traiter,
      fils_non_lus: m.fils.liste.any? ? m.fils.non_lus : nil
    }
  end

  # Le salon d'un projet (`recording` du Campfire, déjà résolu par l'appelant).
  def salon(recording, avant: nil)
    projet = recording.bucket
    lignes = recording.recordable.lines
    portee = lignes.dans_le_flux.includes(:creator, :chatbot, :attachment_attachment, :voice_note_attachment, thread_parent: :creator)
    seuil = avant ? nil : CampfireRead.read_at_for(user: @user, campfire: recording.recordable)
    noms = Recording.where(recordable_type: "Campfire", bucket_id: projet.id, status: "active").count > 1
    {
      conversation: {
        lieu: "canal", id: recording.id,
        nom: noms ? "#{projet.name} · #{recording.title}" : projet.name,
        projet: { id: projet.id, name: projet.name },
        archive: projet.archived?,
        lecture_seule: projet.archived? || !ProjectWriteGuarded.writable?(projet, @user),
        # La porte qui pose le hub du salon dans la session avant la Messagerie v1.
        v1: Rails.application.routes.url_helpers.ouvrir_path("salon", recording.id)
      },
      **fenetre(lignes, portee, avant, seuil)
    }
  end

  def ping(conversation, avant: nil)
    messages = conversation.ping_messages
    portee = messages.dans_le_flux.includes(:creator, :voice_note_attachment, :files_attachments, thread_parent: :creator)
    seuil = avant ? nil : conversation.last_read_at_for(@user)
    {
      conversation: {
        lieu: "direct", id: conversation.id, nom: conversation.title_for(@user), projet: nil,
        archive: false, lecture_seule: false,
        participants: (conversation.participants - [ @user ]).map { |u| { id: u.id, name: u.full_name } },
        v1: Rails.application.routes.url_helpers.ouvrir_path("ping", conversation.id)
      },
      **fenetre(messages, portee, avant, seuil)
    }
  end

  def message(m)
    auteur = m.creator || (m.respond_to?(:chatbot) ? m.chatbot : nil)
    {
      id: m.id,
      corps: m.body.to_s,
      auteur: auteur && { id: (m.creator_id || auteur.id), name: auteur.is_a?(User) ? auteur.full_name : auteur.name },
      mien: m.creator_id.present? && m.creator_id == @user.id,
      created_at: m.created_at,
      reponses: m.thread_replies_count.to_i,
      # Une réponse de fil « envoyée aussi dans le canal » : l'auteur de la racine.
      fil_de: m.thread_parent && (m.thread_parent.creator&.full_name),
      fil_racine_id: m.thread_parent_id,
      pieces: pieces?(m)
    }
  end

  private

  # Sans `avant` : le premier écran. Avec : la page juste avant ce message,
  # cherché DANS ce canal (un id d'ailleurs est un 404).
  def fenetre(base, portee, avant, seuil)
    table = base.klass.quoted_table_name
    ordre = Arel.sql("#{table}.created_at DESC, #{table}.id DESC")
    if avant
      repere = base.find(avant)
      lignes = portee.where("(#{table}.created_at, #{table}.id) < (?, ?)", repere.created_at, repere.id)
                     .order(ordre).limit(PAGE_ANCIENNE + 1).to_a.reverse
      plus = lignes.size > PAGE_ANCIENNE
      lignes = lignes.last(PAGE_ANCIENNE)
      return { messages: lignes.map { |l| message(l) }, plus_anciens: plus, frontiere_id: nil }
    end

    lignes = portee.order(ordre).limit(PREMIER_ECRAN + PAGE_ANCIENNE + 1).to_a.reverse
    frontiere = PingConversation.new.unread_boundary_id(messages: lignes, since: seuil, viewer: @user)
    garder = PREMIER_ECRAN
    if frontiere && (index = lignes.index { |l| l.id == frontiere })
      garder = [ garder, lignes.size - index + 5 ].max
    end
    { messages: lignes.last(garder).map { |l| message(l) }, plus_anciens: lignes.size > garder, frontiere_id: frontiere }
  end

  def pieces?(m)
    return true if m.voice_note.attached?
    return m.attachment.attached? if m.respond_to?(:attachment)

    m.respond_to?(:files) && m.files.attached?
  end

  def canal(c, court: false)
    { lieu: "canal", id: c.recording.id, nom: court ? c.recording.title : c.nom, projet_id: c.project.id,
      non_lus: c.unread, sourdine: c.sourdine }
  end

  def direct(d)
    conv = d.conversation
    { lieu: "direct", id: conv.id, nom: conv.title_for(@user), groupe: conv.group?,
      participants: (conv.participants - [ @user ]).map { |u| { id: u.id, name: u.full_name } },
      non_lus: d.unread, sourdine: d.sourdine }
  end

  # Même couleur que la pastille du dossier en v1 (`DashboardHelper#folder_color`).
  def couleur_du_dossier(dossier) = dossier.color.to_s.start_with?("#") ? dossier.color : "#5b5781"
end
