# ── LA MESSAGERIE — le sommaire de la vue « façon Slack » ────────────────────
#
# Michael, le 2026-10-05 : « L'un des plus gros challenges des semaines à venir
# va être de quitter Slack. » La vue qu'il demande rassemble en un écran ce qui
# vivait à deux endroits — les salons Chat des projets et les pings de la barre
# latérale — avec, à gauche, une colonne qui ressemble à celle de Slack :
#
#   1. les FAVORIS : les canaux et messages directs que la personne y a mis
#      (`ChannelFavorite`, Michael, 2026-12-23 ; avant, les salons des projets
#      étoilés, repris par la migration) ;
#   1 bis. le QG du hub (« Semisto HQ », Michael, 2026-10-07) : ses salons sont
#      ceux de tout le monde, ils ont leur propre section sous les favoris ;
#      un salon du QG n'en sort que si la personne le met en favori elle-même ;
#   2. les CANAUX, rangés par DOSSIER exactement comme sur l'accueil — un salon
#      d'un projet du dossier « Projets clients » est sous « Projets clients » ;
#   3. les canaux dont le projet n'a pas de dossier (« Autres canaux ») ;
#   4. les MESSAGES DIRECTS — les pings.
#
# Et AU-DESSUS de tout, les NON LUS (Michael, 2026-10-05 : « tous les canaux et
# pings avec de nouveaux messages doivent remonter tout en haut ») : canaux et
# messages directs mêlés, le plus récemment actif d'abord. Comme un favori, une
# ligne non lue n'est plus répétée à sa place habituelle ; elle y retourne
# dès qu'elle est lue.
#
# Cet objet ne fait que RANGER. Il ne réécrit aucune règle :
#   • quels salons comptent pour moi : `Campfire.ids_for_member` (#1262) — les
#     projets dont je suis membre, Chat allumé au projet et au hub ;
#   • combien de lignes m'attendent : `Campfire.unread_line_counts_for` ;
#   • quels pings : `PingConversation.for_participant`, et leur non-lu par
#     `PingConversation.unread_message_counts_for` — la mesure de la My Bar.
#
# Un favori apparaît UNIQUEMENT en haut, plus à sa place habituelle : c'est le
# comportement de Slack, et une même ligne deux fois dans une colonne courte
# se lit comme un doublon.
class MessagingHub
  # Un projet peut porter PLUSIEURS salons (#825) — l'import Slack en pose un
  # par canal quand plusieurs canaux visent le même projet (#general, #life…
  # tous vers le QG). Le nom du projet seul ferait alors trois lignes « QG » :
  # on lui accole le titre du salon, et seulement dans ce cas.
  # `sourdine` (#1447) : la personne a mis ce canal en sourdine — grisé, sans
  # pastille, en bas de son groupe, jamais remonté dans « Non lus ».
  # `favori` (2026-12-23) : la personne l'a mis dans ses favoris.
  Channel = Data.define(:recording, :project, :unread, :plusieurs, :activite, :sourdine, :favori) do
    def nom = plusieurs ? "#{project.name} · #{recording.title}" : project.name
  end
  Section = Data.define(:cle, :titre, :icone, :canaux, :dossier)
  Direct = Data.define(:conversation, :unread, :sourdine, :favori) do
    def activite = conversation.updated_at
  end

  attr_reader :user, :hub

  def initialize(user:, hub:)
    @user = user
    @hub = hub
  end

  # Canaux et messages directs qui ont du nouveau, le plus récent d'abord.
  def non_lus
    @unread ||= (canaux + directs).select { |l| l.unread.positive? && !l.sourdine }
                                   .sort_by { |l| -(l.activite || Time.at(0)).to_f }
  end

  # Le seul endroit où il y a du nouveau, s'il n'y en a qu'un : le bouton de la
  # My Bar y mène tout droit.
  def only_unread = non_lus.one? ? non_lus.first : nil

  # Les favoris lus : canaux d'abord (par nom), puis messages directs (le plus
  # récemment actif d'abord), ceux en sourdine en bas.
  def favoris
    @favorites ||= (read_channels.select(&:favori) + directs.select { |d| d.favori && !(d.unread.positive? && !d.sourdine) })
                 .sort_by.with_index { |l, i| [ l.sourdine ? 1 : 0, i ] }
  end

  # Les salons du QG (`kind: "hq"`, un seul par hub) : la section « Semisto HQ »,
  # titrée du nom du projet, entre les favoris et les dossiers. nil s'il n'y en
  # a aucun à montrer.
  def qg
    @qg ||= begin
      rows = read_channels.select { |c| c.project.hq? && !c.favori }.sort_by.with_index { |c, i| [ c.sourdine ? 1 : 0, i ] }
      Section.new(cle: "qg", titre: rows.first.project.name, icone: nil, canaux: rows, dossier: nil) if rows.any?
    end
  end

  # Les dossiers DANS L'ORDRE que la personne a posé (`Folder.ordered`), sans
  # les vides : un titre de section sans rien dessous est du bruit.
  def sections
    @sections ||= begin
      remaining = read_channels.reject { |c| c.favori || c.project.hq? }.sort_by.with_index { |c, i| [ c.sourdine ? 1 : 0, i ] }
      by_folder = remaining.group_by { |c| c.project.folder_id }
      folders = hub.folders.ordered.select { |f| by_folder.key?(f.id) }
      list = folders.map { |f| Section.new(cle: "folder_#{f.id}", titre: f.name, icone: f.icon, canaux: by_folder[f.id], dossier: f) }
      if by_folder.key?(nil)
        list << Section.new(cle: "sans_dossier", titre: nil, icone: nil, canaux: by_folder[nil], dossier: nil)
      end
      list
    end
  end

  # Tous mes canaux, triés par nom (projet, puis salon s'il y en a plusieurs) (insensible à la casse et aux
  # accents, comme on cherche un nom dans une liste).
  def canaux
    @channels ||= begin
      ids = Campfire.ids_for_member(user, hub)
      if ids.empty?
        []
      else
        unread = Campfire.unread_line_counts_for(user, ids)
        # La dernière ligne, pour ranger les non lus — seulement pour eux.
        with_news = unread.select { |_, n| n.to_i.positive? }.keys
        activity = with_news.any? ? CampfireLine.where(campfire_id: with_news).dans_le_flux.group(:campfire_id).maximum(:created_at) : {}
        channels = Recording.where(recordable_type: "Campfire", recordable_id: ids).includes(:bucket).to_a
        by_project = channels.group_by(&:bucket_id).transform_values(&:size)
        muted = ChannelMute.ids_for(user, "Campfire")
        favorites = ChannelFavorite.ids_for(user, "Campfire")
        channels.map { |r| Channel.new(recording: r, project: r.bucket, unread: unread[r.recordable_id].to_i, plusieurs: by_project[r.bucket_id] > 1, activite: activity[r.recordable_id], sourdine: muted.include?(r.recordable_id), favori: favorites.include?(r.recordable_id)) }
                 .sort_by { |c| I18n.transliterate(c.nom.to_s).downcase }
      end
    end
  end

  # Les canaux des projets ARCHIVÉS (Michael, 2026-10-07). Ils ne sont dans
  # aucune section : la colonne ne les montre que quand on les CHERCHE dans
  # « Aller à », et ils s'ouvrent en lecture seule — désarchiver le projet
  # réactive le canal. Jamais de non-lu ni de sourdine : on n'y écrit plus.
  def archives
    @archives ||= begin
      ids = Campfire.ids_for_member(user, hub, statut: "archived")
      channels = ids.empty? ? [] : Recording.where(recordable_type: "Campfire", recordable_id: ids).includes(:bucket).to_a
      by_project = channels.group_by(&:bucket_id).transform_values(&:size)
      channels.map { |r| Channel.new(recording: r, project: r.bucket, unread: 0, plusieurs: by_project[r.bucket_id] > 1, activite: nil, sourdine: false, favori: false) }
            .sort_by { |c| I18n.transliterate(c.nom.to_s).downcase }
    end
  end

  # Les conversations privées, la plus récemment active en haut — l'ordre de
  # la rangée de la barre latérale, sans son plafond de vingt.
  def directs
    @directs ||= begin
      conversations = PingConversation.for_participant(user, hub)
                                      .includes(:participants, ping_participants: :user)
                                      .with_attached_cover
                                      .order(updated_at: :desc).to_a
      unread = PingConversation.unread_message_counts_for(user, conversations)
      muted = ChannelMute.ids_for(user, "PingConversation")
      favorites = ChannelFavorite.ids_for(user, "PingConversation")
      conversations.map { |c| Direct.new(conversation: c, unread: unread[c.id].to_i, sourdine: muted.include?(c.id), favori: favorites.include?(c.id)) }
    end
  end

  # Les messages directs à leur place habituelle : ceux qui ont du nouveau
  # sont montés en tête, les favoris sont en haut.
  def read_directs = directs.reject { |d| (d.unread.positive? && !d.sourdine) || d.favori }.sort_by.with_index { |d, i| [ d.sourdine ? 1 : 0, i ] }

  def vide? = canaux.empty? && directs.empty?

  # #1444 — les fils de discussion que je suis, et leur total de non-lus (la
  # pastille de l'entrée « Fils » de la colonne).
  def fils
    @threads ||= MessagingHub::ThreadsView.new(user: user, hub: hub,
                                   campfire_ids: canaux.map { |c| c.recording.recordable_id },
                                   conversation_ids: directs.map { |d| d.conversation.id })
  end

  # « Gardés de côté » (2026-11-04) : combien de messages gardés attendent
  # d'être traités — la pastille de l'entrée de la colonne.
  def gardes_a_traiter
    @guards_to_process ||= SavedMessage.for_owner(user, hub).open.count
  end

  # Le nom d'un canal ou d'une conversation, pour la vue « Fils ».
  def nom_du_canal(campfire_id) = canaux.find { |c| c.recording.recordable_id == campfire_id }&.nom

  def conversation(id) = directs.find { |d| d.conversation.id == id }&.conversation

  def channel_recording(campfire_id) = canaux.find { |c| c.recording.recordable_id == campfire_id }&.recording

  private

  def read_channels = canaux.reject { |c| c.unread.positive? && !c.sourdine }
end
