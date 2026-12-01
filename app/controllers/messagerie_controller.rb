# La Messagerie — la vue « façon Slack » (demande Michael du 2026-10-05).
#
# Trois écrans qui n'en font qu'un : la colonne de gauche (le sommaire, cf.
# `Messagerie`) est toujours là ; le panneau principal porte le salon ou la
# conversation choisis, ou une invitation à en choisir un.
#
# Le panneau ne réécrit PAS le chat : il rend les mêmes partiels que
# `campfires#show` et `pings#show` (`campfires/_room`, `pings/_room`), avec les
# mêmes cibles de diffusion — un message envoyé ailleurs arrive ici en direct,
# et l'inverse. Ce qui change est le registre visuel (avatars carrés, fil sans
# bulles, pas de « Répondre »), porté par la classe `tn-messagerie` en CSS.
class MessagerieController < ApplicationController
  GARDES_MAX = 200
  # 2026-11-16 (Michael : « d'abord vide, quelques secondes, puis tout apparaît
  # d'un coup ») : le fil arrive avec ses dernières lignes, assez pour remplir
  # l'écran, et le reste suit dans un cadre (`older`). Rendre cent lignes
  # coûtait les deux tiers de la page.
  FIRST_LINES = 30
  OLDER_PAGE = 70
  PING_INCLUDES = [ :creator, :reply_to, :boosts, { mentions: :mentioned_user, thread_parent: :creator, thread_replies: :creator, link_preview: { image_attachment: :blob } } ].freeze

  before_action :require_hub
  # Le sommaire se calcule APRÈS le marquage « lu » du salon ou de la
  # conversation ouverts : sinon celle qu'on vient d'ouvrir resterait en tête,
  # dans les non lus, le temps d'une page.
  before_action :charger_sommaire, only: %i[show fils saved]

  # Le bouton Pings de la My Bar arrive ici avec `nouveau=1` : s'il n'y a du
  # nouveau qu'à UN endroit, on y va tout droit (Michael, 2026-10-05).
  #
  # Sinon, on revient là où l'on était en quittant la vue (Michael,
  # 2026-10-05) : le dernier salon ou ping ouvert, retenu par hub dans la
  # session. Seul le « ← » du téléphone (`liste=1`) veut la liste. Un endroit
  # devenu inaccessible (ping quitté ou archivé, projet dont on est sorti,
  # outil éteint) s'oublie, et l'on retombe sur la liste.
  def show
    if params[:nouveau].present? && (seul = @messagerie.seul_non_lu)
      return redirect_to(dans_le_panneau(seul.is_a?(Messagerie::Canal) ? messagerie_salon_path(seul.recording) : messagerie_ping_path(seul.conversation)))
    end
    return if params[:liste].present?

    if (chemin = dernier_endroit_accessible)
      redirect_to dans_le_panneau(chemin)
    end
  end

  def salon
    @recording = visible_recording!("Campfire", params[:id])
    charger_lignes(@recording.recordable)
    ApercuDeLien.precharger!(@lines)
    @reply_to = nil
    # Le trait « Nouveaux messages », comme dans un ping (#871) : le seuil se lit
    # AVANT le marquage, sinon il vaudrait « maintenant ».
    seuil = CampfireRead.read_at_for(user: Current.user, campfire: @recording.recordable)
    @unread_boundary_id = frontiere_des_nouveaux(@lines, seuil)
    @lines, @older = first_screen(@lines, @unread_boundary_id, lieu: "salon") unless @fenetre_ancienne
    ouvrir_le_fil(@recording.recordable.lines)
    # Même garde que `campfires#show` : survoler un lien n'est pas lire (#872).
    unless requete_speculative?
      CampfireRead.touch_read(user: Current.user, campfire: @recording.recordable)
      Notification.broadcast_count_to(Current.user, current_hub)
      # Un canal archivé se consulte en passant : y revenir d'office en
      # rouvrant la Messagerie ramènerait à un endroit où l'on n'écrit plus.
      retenir_endroit("salon", @recording.id) unless salon_archive?(@recording)
    end
    charger_sommaire
  end

  def ping
    @conversation = PingConversation.for_participant(Current.user, current_hub).find(params[:id])
    # #871 — le seuil AVANT le marquage, comme `pings#show`.
    seuil = @conversation.last_read_at_for(Current.user)
    unless requete_speculative?
      @conversation.mark_read_for(Current.user)
      retenir_endroit("ping", @conversation.id)
    end
    @messages = @conversation.ping_messages.dans_le_flux.includes(*PING_INCLUDES)
                             .order(created_at: :desc, id: :desc).limit(FIRST_LINES + OLDER_PAGE + 1).to_a.reverse
    @unread_boundary_id = @conversation.unread_boundary_id(messages: @messages, since: seuil, viewer: Current.user)
    @messages, @older = first_screen(@messages, @unread_boundary_id, lieu: "ping")
    ouvrir_le_fil(@conversation.ping_messages)
    @reply_to = nil
    charger_sommaire
  end

  # The page of lines just before `before`, for the frame left at the top of
  # the thread by `first_screen`. Same access rules as the screen itself.
  def older
    if params[:lieu] == "ping"
      @conversation = PingConversation.for_participant(Current.user, current_hub).find(params[:id])
      base = @conversation.ping_messages
      scope = base.dans_le_flux.includes(*PING_INCLUDES)
    else
      @recording = visible_recording!("Campfire", params[:id])
      base = @recording.recordable.lines
      scope = base.dans_le_flux.includes(*CampfireLine::AVEC_LE_FIL, link_preview: { image_attachment: :blob })
    end
    before = base.find(params[:before])
    table = base.klass.quoted_table_name
    rows = scope.where("(#{table}.created_at, #{table}.id) < (?, ?)", before.created_at, before.id)
                .order(Arel.sql("#{table}.created_at DESC, #{table}.id DESC")).limit(OLDER_PAGE + 1).to_a.reverse
    beyond = rows.shift if rows.size > OLDER_PAGE
    @frame_id = older_frame_id(params[:lieu], before.id)
    @older = older_frame(rows.first, beyond.created_at.to_date, lieu: params[:lieu], eager: false) if beyond && rows.any?
    if @recording
      @lines = rows
      ApercuDeLien.precharger!(@lines)
    else
      @messages = rows
    end
    render layout: false
  end

  # #1447 — la sourdine d'un canal, propre à la personne. Même résolution du
  # canal que l'écran qui l'affiche : un salon visible, un ping où l'on
  # participe — sinon 404, comme pour le lire.
  def sourdine
    ChannelMute.mute!(Current.user, canal_de_la_requete)
    retour_au_canal
  end

  def reactiver
    ChannelMute.unmute!(Current.user, canal_de_la_requete)
    retour_au_canal
  end

  # « Ne plus suivre ce fil » (2026-10-28) : la racine est cherchée DANS le
  # canal de la requête, lui-même résolu comme pour le lire — sinon 404.
  def ne_plus_suivre
    ThreadUnfollow.unfollow!(Current.user, fil_de_la_requete)
    retour_au_fil
  end

  def suivre
    ThreadUnfollow.follow!(Current.user, fil_de_la_requete)
    retour_au_fil
  end

  # « Quelqu'un écrit » (Michael, 2026-10-05) : l'icône Pings de la My Bar
  # s'anime chez ceux qui liraient le message. Rien n'est enregistré — c'est un
  # signal, diffusé sur le flux personnel de chacun, que `activite_controller`
  # éteint seul. Les destinataires sont ceux que le message rendrait non-lu :
  # les abonnés du salon, les participants de la conversation ; jamais
  # l'auteur, jamais Nova. Une diffusion par personne et par lieu toutes les
  # trois secondes au plus, quel que soit le rythme des frappes.
  def ecrit
    destinataires =
      if params[:lieu] == "salon"
        salon = openable_recordings.where(recordable_type: "Campfire").find(params[:id])
        User.where(id: salon.subscriptions.select(:user_id))
      else
        PingConversation.for_participant(Current.user, current_hub).find(params[:id]).participants
      end

    cle = [ "messagerie-ecrit", Current.user.id, params[:lieu], params[:id] ].join(":")
    if Rails.cache.write(cle, true, expires_in: 3.seconds, unless_exist: true)
      destinataires.where.not(id: Current.user.id).where(kind: "human").find_each do |destinataire|
        Turbo::StreamsChannel.broadcast_replace_to destinataire, current_hub, :notifications,
                                                   target: "my_bar_pings_activite",
                                                   partial: "shared/my_bar_pings_activite",
                                                   locals: { qui: Current.user.display_name }
      end
    end
    head :no_content
  end

  # La recherche DANS un canal (#1446) : les messages du salon ou de la
  # conversation qui contiennent TOUS les mots tapés, accents et casse ignorés,
  # les plus récents d'abord. Le champ cherche à la frappe et ne re-rend que le
  # frame des résultats ; un résultat rouvre le canal SUR ce message (`autour`),
  # même s'il date d'avant les 100 dernières lignes.
  RESULTATS_MAX = 50

  def recherche
    @mots = params[:q].to_s.split.first(8)
    portee =
      if params[:lieu] == "salon"
        @recording = visible_recording!("Campfire", params[:id])
        @recording.recordable.lines
      else
        @conversation = PingConversation.for_participant(Current.user, current_hub).find(params[:id])
        @conversation.ping_messages
      end
    # « De : » — les seules personnes proposées sont celles qui ont écrit ici.
    @auteurs = User.where(id: portee.select(:creator_id)).sort_by { |u| u.display_name.to_s.downcase }
    @auteur = @auteurs.find { |u| u.id.to_s == params[:de].to_s }

    @resultats =
      if @mots.empty?
        []
      else
        trouves = @mots.reduce(portee) { |scope, mot| scope.search(mot) }
        trouves = trouves.where(creator_id: @auteur.id) if @auteur
        trouves.includes(:creator).order(created_at: :desc, id: :desc).limit(RESULTATS_MAX).to_a
      end
    charger_sommaire unless turbo_frame_request?
  end

  # #1444 — la vue « Fils » : les fils que je suis, avec leurs non-lus.
  def fils
  end

  # « Gardés de côté » (2026-11-04) : mes marques, à traiter (les plus récentes
  # d'abord) ou traitées. Un message dont le canal m'est devenu inaccessible se
  # tait : sa marque reste, il revient si l'accès revient.
  def saved
    @statut_gardes = params[:status] == "completed" ? "completed" : "open"
    marques = SavedMessage.for_owner(Current.user, current_hub).preload(:personal_reminder, message: :creator)
    marques = @statut_gardes == "completed" ? marques.completed.order(completed_at: :desc) : marques.open.order(created_at: :desc)
    @gardes = marques.limit(GARDES_MAX).to_a.select(&:message)
    lignes, directs = @gardes.map(&:message).partition { |m| m.is_a?(CampfireLine) }
    @salons = openable_recordings.where(recordable_type: "Campfire", recordable_id: lignes.map(&:campfire_id).uniq)
                                 .where.not(status: "trashed").preload(:bucket).index_by(&:recordable_id)
    @conversations = PingConversation.for_participant(Current.user, current_hub)
                                     .where(id: directs.map(&:ping_conversation_id).uniq).index_by(&:id)
  end

  private

  # Les 100 dernières lignes — ou, quand la recherche mène à un message plus
  # ancien (`autour`), une fenêtre AUTOUR de lui : 40 avant, 60 après. Le fil
  # n'a pas de pagination vers le passé ; sans cette fenêtre, un résultat d'il
  # y a deux ans ouvrirait le canal sans rien montrer.
  def charger_lignes(campfire)
    lignes = campfire.lines.dans_le_flux.includes(*CampfireLine::AVEC_LE_FIL, link_preview: { image_attachment: :blob })
    @lines = lignes.order(:created_at, :id).last(FIRST_LINES + OLDER_PAGE + 1)
    cible = params[:autour].presence && campfire.lines.find_by(id: params[:autour])
    return if cible.nil? || @lines.any? { |l| l.id == cible.id }

    avant = lignes.where("(campfire_lines.created_at, campfire_lines.id) < (?, ?)", cible.created_at, cible.id)
                  .order(created_at: :desc, id: :desc).limit(40).to_a.reverse
    apres = lignes.where("(campfire_lines.created_at, campfire_lines.id) >= (?, ?)", cible.created_at, cible.id)
                  .order(:created_at, :id).limit(60).to_a
    @lines = avant + apres
    @fenetre_ancienne = true
  end

  # Le panneau du fil (#1444), quand l'URL en nomme un : sa racine — cherchée
  # DANS ce canal, un id d'ailleurs est un 404 —, ses réponses, et le marqueur
  # « lu » du fil. Une réponse nommée ouvre le fil de sa racine.
  def ouvrir_le_fil(messages)
    return if params[:fil].blank?

    @fil = messages.find(params[:fil]).racine_du_fil
    @reponses_du_fil = @fil.thread_replies.includes(:creator, :boosts, reply_to: :creator).to_a
    ThreadRead.marquer!(user: Current.user, root: @fil) unless requete_speculative?
  end

  # Même règle que `PingConversation#unread_boundary_id` : la première ligne
  # postérieure au seuil qui n'est pas de nous, sauf si elle ouvre la fenêtre —
  # un trait au-dessus de tout ne sépare rien.
  def frontiere_des_nouveaux(lignes, seuil)
    return nil if seuil.nil?

    index = lignes.index { |l| l.created_at > seuil && l.creator_id != Current.user.id }
    index.nil? || index.zero? ? nil : lignes[index].id
  end

  # Le dernier salon ou ping ouvert, par hub — un id de salon n'a pas de sens
  # dans un autre hub. Pas sur un préchargement : survoler n'est pas ouvrir.
  def retenir_endroit(lieu, id)
    session[:messagerie_dernier] = (session[:messagerie_dernier] || {}).merge(current_hub.id.to_s => "#{lieu}:#{id}")
  end

  def dernier_endroit_accessible
    lieu, id = (session[:messagerie_dernier] || {})[current_hub.id.to_s].to_s.split(":", 2)
    chemin =
      case lieu
      when "salon"
        salon = openable_recordings.where(recordable_type: "Campfire").where.not(recordings: { status: "trashed" }).find_by(id: id)
        messagerie_salon_path(salon) if salon && !tool_disabled_dans_le_hub?(salon)
      when "ping"
        conversation = PingConversation.for_participant(Current.user, current_hub).find_by(id: id)
        messagerie_ping_path(conversation) if conversation
      end
    session[:messagerie_dernier] = session[:messagerie_dernier].except(current_hub.id.to_s) if lieu && chemin.nil?
    chemin
  end

  def canal_de_la_requete
    if params[:lieu] == "ping"
      @conversation = PingConversation.for_participant(Current.user, current_hub).find(params[:id])
    else
      @recording = visible_recording!("Campfire", params[:id])
      @recording.recordable
    end
  end

  def fil_de_la_requete
    canal = canal_de_la_requete
    messages = canal.is_a?(PingConversation) ? canal.ping_messages : canal.lines
    @fil = messages.find(params[:fil]).racine_du_fil
  end

  def retour_au_fil
    chemin = params[:lieu] == "ping" ? messagerie_ping_fil_path(@conversation, @fil) : messagerie_salon_fil_path(@recording, @fil)
    redirect_to dans_le_panneau(chemin), status: :see_other
  end

  def retour_au_canal
    Notification.broadcast_count_to(Current.user, current_hub)
    redirect_to(params[:lieu] == "ping" ? messagerie_ping_path(@conversation) : messagerie_salon_path(@recording), status: :see_other)
  end

  # Le premier chargement du panneau est une navigation du cadre, pas
  # une visite Turbo : il n'a pas l'en-tête, seulement `panneau=1`, qu'une
  # redirection perdrait — et la page arriverait avec tout son chrome dans le
  # cadre.
  def dans_le_panneau(chemin)
    return chemin unless params[:panneau] == "1"

    "#{chemin}#{chemin.include?("?") ? "&" : "?"}panneau=1"
  end

  # The first screen of a thread: its last FIRST_LINES lines, or more when the
  # "new messages" divider sits higher, so that it is always shown. `items` is
  # chronological and holds one line more than it may show when older ones
  # exist. Returns the shown lines and the frame that fetches the rest (nil
  # when there is nothing older).
  def first_screen(items, boundary_id, lieu:)
    keep = FIRST_LINES
    if boundary_id && (index = items.index { |item| item.id == boundary_id })
      keep = [ keep, items.size - index + 5 ].max
    end
    return [ items, nil ] if items.size <= keep

    shown = items.last(keep)
    hidden = items[0...-keep]
    [ shown, older_frame(shown.first, hidden.last.created_at.to_date, lieu: lieu, eager: true) ]
  end

  def older_frame(oldest_shown, cut_day, lieu:, eager:)
    url = lieu == "ping" ? messaging_ping_older_path(params[:id], before: oldest_shown.id) : messaging_channel_older_path(params[:id], before: oldest_shown.id)
    { id: older_frame_id(lieu, oldest_shown.id), url: url, cut_day: cut_day, eager: eager }
  end

  def older_frame_id(lieu, before_id)
    "older_#{lieu == "ping" ? "ping" : "salon"}_#{before_id}"
  end

  def charger_sommaire
    @messagerie = Messagerie.new(user: Current.user, hub: current_hub)
  end
end
