module Api
  module V1
    # v2 : la Messagerie en React (`/app/messaging`), dans le hub courant (X-Hub-Id,
    # sinon celui de la session), comme l'écran v1 `/messaging`.
    #
    # Les accès sont ceux de `MessagerieController`, sans en réécrire un :
    #   • la colonne : `Messagerie` (salons de mes projets, Chat allumé au projet
    #     et au hub ; mes conversations actives de ce hub) ;
    #   • ouvrir un salon : `Recording.openable_by`, ni à la corbeille ni dans un
    #     outil éteint par le hub (la garde de `visible_recording!`) ;
    #   • ouvrir un message direct : `PingConversation.for_participant` ;
    #   • écrire : la garde du MODÈLE (`ProjectWriteGuarded`, salon d'un projet
    #     archivé) répond `read_only_project`.
    # Les gestes sur un message déjà parti (modifier, supprimer, réagir, masquer
    # l'aperçu) passent par les portes qui existaient avant la v2 :
    # `/recordings/:salon/lines/:id…` et `/pings/:ping/messages/:id…`.
    # Lire ne marque rien : `POST …/read` le fait, comme l'ouverture du panneau v1,
    # après que le client a lu le trait « Nouveaux messages ».
    class MyMessagingController < BaseController
      before_action -> { require_scope!(:projecto) }
      rescue_from ApiDirectUpload::Refused, with: :refused_attachment
      # « … écrit » : le client signale au plus toutes les 3 s ; au-delà de 30
      # signaux par minute et par personne, c'est un script, pas une frappe.
      rate_limit to: 30, within: 1.minute, only: %i[writes_channel writes_ping], store: MessagingHub::WriteAction::Cadence, name: "ecrit",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("too_many_requests", :too_many_requests) }

      # Au plus autant de fichiers par envoi (la v1 n'en limite aucun ; une
      # borne évite qu'une requête crée des centaines de lignes d'un coup).
      MAX_FILES = 20
      # Le sélecteur de personnes : assez pour un hub entier, borné quand même.
      MAX_PEOPLE = 200
      # Et autant d'octets par message, tous fichiers compris ; une note vocale
      # (quelques minutes d'Opus) reste bien en dessous de sa propre borne.
      TOTAL_MAX = 200.megabytes
      NOTE_MAX = 25.megabytes

      def index
        render json: { messaging: view.toc }
      end

      def room
        render json: view.room(requested_channel, before: params[:before].presence)
      end

      def ping
        render json: view.ping(requested_conversation, before: params[:before].presence)
      end

      # Fichiers et note vocale : des `signed_id` de `POST /direct_uploads`,
      # réservés par MOI pour CE hub (`ApiDirectUpload.blob_for!`) ; un autre
      # `signed_id` n'attache rien. Un message part avec ses fichiers seuls.
      def write_channel
        recording = requested_channel
        files, note = requested_records
        return render_error("body_required", :unprocessable_content) if empty_body? && files.empty? && note.nil?

        # Répondre en citant : la ligne citée est cherchée DANS ce salon, comme
        # en v1 (`CampfireLinesController#create`) ; un id d'ailleurs ne cite rien.
        rows = recording.recordable.lines
        cite = rows.find_by(id: params[:reply_to_id].presence)
        # #1444, répondre dans un fil : la racine est cherchée DANS ce salon
        # (un id d'ailleurs est un 404, comme en v1).
        root = rows.find(params[:thread_parent_id]) if params[:thread_parent_id].present?
        # Une ligne ne porte qu'UN fichier, comme en v1 : le premier part avec
        # le texte et la note, chacun des suivants devient sa propre ligne.
        row = rows.new(creator: Current.user, **body, reply_to: cite, **in_thread(root))
        row.voice_note.attach(note) if note
        row.attachment.attach(files.first) if files.any?
        CampfireLine.transaction do
          row.save!
          files.drop(1).each do |blob|
            following = rows.new(creator: Current.user, **in_thread(root), sending_follow_up: true)
            following.attachment.attach(blob)
            following.save!
          end
        end
        mark_channel_read(recording)
        ThreadRead.mark!(user: Current.user, root: row.thread_root) if root
        render json: { message: view.message(row) }, status: :created
      end

      def write_ping
        conversation = requested_conversation
        files, note = requested_records
        return render_error("body_required", :unprocessable_content) if empty_body? && files.empty? && note.nil?

        messages = conversation.ping_messages
        cite = messages.find_by(id: params[:reply_to_id].presence)
        root = messages.find(params[:thread_parent_id]) if params[:thread_parent_id].present?
        message = messages.new(creator: Current.user, **body, reply_to: cite, **in_thread(root))
        message.files.attach(files) if files.any?
        message.voice_note.attach(note) if note
        message.save!
        conversation.mark_read_for(Current.user)
        ThreadRead.mark!(user: Current.user, root: message.thread_root) if root
        render json: { message: view.message(message) }, status: :created
      end

      # Le panneau d'un fil (#1444) : la racine cherchée DANS la conversation.
      # Lire ne marque rien : `POST …/threads/:fil/read` le fait.
      def channel_thread
        render json: view.thread(requested_channel, params[:thread])
      end

      def ping_thread
        render json: view.thread(requested_conversation, params[:thread])
      end

      def read_channel_thread
        ThreadRead.mark!(user: Current.user, root: requested_channel.recordable.lines.find(params[:thread]).thread_root)
        head :no_content
      end

      def read_ping_thread
        ThreadRead.mark!(user: Current.user, root: requested_conversation.ping_messages.find(params[:thread]).thread_root)
        head :no_content
      end

      # Les personnes à qui je peux écrire dans ce hub, comme le sélecteur v1
      # (`pings/_composer`) : `User.pingable_by` (admin : tout le hub ; sinon
      # celles de mes projets, les admins et Nova). `q` filtre par le nom.
      def people
        reach = User.pingable_by(Current.user, Current.hub)
        if params[:q].present?
          # Accents et casse ignorés, comme le filtre de l'écran : « elodie » trouve Élodie.
          reach = reach.where(*Recording.ilike_unaccent(User::FULL_NAME_SQL, params[:q]))
        end
        render json: { people: reach.limit(MAX_PEOPLE).map { |u| { id: u.id, name: u.full_name, online: u.online? } } }
      end

      # Ouvrir un message direct avec une ou plusieurs personnes (`PingsController#create`) :
      # la conversation qui réunit EXACTEMENT ces personnes et moi, si elle
      # existe, sinon une neuve. Chacune doit être de `User.pingable_by` (403
      # sinon, comme `POST /pings`) ; `name` nomme un groupe.
      def open_ping
        ids = Array(params[:user_ids]).map(&:to_i).reject(&:zero?).uniq - [ Current.user.id ]
        return render_error("pick_someone", :unprocessable_content) if ids.empty?

        other = User.pingable_by(Current.user, Current.hub).where(id: ids).to_a
        return render_error("users_not_pingable", :forbidden) if other.size != ids.size

        conversation = PingConversation.one_on_one(hub: Current.hub, users: [ Current.user, *other ])
        conversation.update!(name: params[:name].to_s.strip.first(80)) if params[:name].present?
        render json: { conversation: { location: "direct", id: conversation.id } }, status: :created
      end

      # La sourdine (#1447), propre à moi : même résolution que pour LIRE la
      # conversation (`MessagerieController#sourdine`), sinon 404.
      def mute_channel
        ChannelMute.mute!(Current.user, requested_channel.recordable)
        head :no_content
      end

      def reactivate_channel
        ChannelMute.unmute!(Current.user, requested_channel.recordable)
        head :no_content
      end

      def mute_ping
        ChannelMute.mute!(Current.user, requested_conversation)
        head :no_content
      end

      def reactivate_ping
        ChannelMute.unmute!(Current.user, requested_conversation)
        head :no_content
      end

      # Les favoris (2026-12-23), propres à moi, sur ce que je peux lire (sinon
      # 404). Un canal archivé reste ce qu'il est : on ne l'y range pas.
      def favorite_channel
        recording = requested_channel
        return render_error("archived_channel", :unprocessable_content) if recording.bucket.archived?

        ChannelFavorite.add!(Current.user, recording.recordable)
        head :no_content
      end

      def remove_channel_favorite
        ChannelFavorite.remove!(Current.user, requested_channel.recordable)
        head :no_content
      end

      def favorite_ping
        ChannelFavorite.add!(Current.user, requested_conversation)
        head :no_content
      end

      def remove_ping_favorite
        ChannelFavorite.remove!(Current.user, requested_conversation)
        head :no_content
      end

      # « En ligne » (`OnlinePresencesController#create`) : le battement d'un écran
      # visible, puis lesquelles des personnes affichées sont en ligne, parmi
      # les membres de CE hub seulement (un id d'ailleurs n'apprend rien).
      def presence
        Current.user.record_seen!(throttle: User::PRESENCE_THROTTLE)
        ids = Array(params[:ids]).map(&:to_i).uniq.first(200)
        render json: { online: ids.empty? ? [] : Current.hub.users.online.where(id: ids).pluck(:id) }
      end

      # La vue « Fils » : ceux que je suis dans ce hub, avec leurs non-lus.
      def threads
        render json: { threads: view.threads }
      end

      def read_channel
        mark_channel_read(requested_channel)
        head :no_content
      end

      def read_ping
        requested_conversation.mark_read_for(Current.user)
        head :no_content
      end

      # Les personnes (et groupes, et « @canal » dans un salon) qu'on peut citer
      # ici : la pièce du typeahead v1 (`MentionsController`, même objet).
      def channel_mentionables
        recording = visible_recordings.where(recordable_type: "Campfire").where.not(status: "trashed").find(params[:id])
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(recording.tool_kind)

        render json: { mentionables: Mentions::ChatAttachment.new(hub: Current.hub, people: recording.bucket.members, channel: true).items.map { mentionable(_1) } }
      end

      # Who is in this channel: the human members of its project, the people
      # who receive its messages, with their presence (online first is the
      # screen's choice). Same visibility as the mentionables: 404 otherwise.
      def channel_members
        recording = visible_recordings.where(recordable_type: "Campfire").where.not(status: "trashed").find(params[:id])
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(recording.tool_kind)

        members = recording.bucket.members.where(kind: "human").to_a.sort_by { I18n.transliterate(_1.full_name.to_s).downcase }
        online = Current.hub.users.online.where(id: members.map(&:id)).pluck(:id).to_set
        render json: { members: members.map { |u| { id: u.id, name: u.full_name, online: online.include?(u.id), me: u.id == Current.user.id } } }
      end

      def ping_mentionables
        people = requested_conversation.participants
        render json: { mentionables: Mentions::ChatAttachment.new(hub: Current.hub, people: people).items.map { mentionable(_1) } }
      end

      # « … écrit » (`MessagerieController#ecrit`, même règle : `MessagingHub::WriteAction`) :
      # les abonnés du salon, les participants de la conversation, au plus une
      # fois toutes les trois secondes. Rien n'est enregistré.
      def writes_channel
        channel = requested_channel
        MessagingHub::WriteAction.report!(author: Current.user, hub: Current.hub, location: "canal", id: channel.id,
                                    recipients: User.where(id: channel.subscriptions.select(:user_id)))
        head :no_content
      end

      def writes_ping
        conversation = requested_conversation
        MessagingHub::WriteAction.report!(author: Current.user, hub: Current.hub, location: "direct", id: conversation.id,
                                    recipients: conversation.participants)
        head :no_content
      end

      # Créer un canal (`MessagingChannelsController`) : les projets proposés
      # sont ceux dont je suis MEMBRE (actifs, hors modèles), et le canal est un
      # salon Chat du projet (`install_tool!`), comme en v1.
      def projects_for_channel
        render json: { offered: Tool.hub_offers?("campfire", Current.hub),
                       projects: projects_for_channel_scope.order(:name).map { |p| { id: p.id, name: p.name } } }
      end

      def create_channel
        return render_error("tool_disabled", :forbidden) unless Tool.hub_offers?("campfire", Current.hub)

        project = projects_for_channel_scope.find_by(id: params[:project_id])
        name = params[:name].to_s.strip
        return render_error("project_required", :unprocessable_content) if project.nil?
        return render_error("name_required", :unprocessable_content) if name.blank?

        # Un canal ajouté à un chat éteint le rallume ; un projet sans salon
        # ne reçoit pas « Général » en plus (v1, à l'identique).
        project.enable_chat!(creator: Current.user) if project.rooms.any? && !project.chat_enabled?
        tool = project.install_tool!(kind: "campfire", name: name.first(80), creator: Current.user)
        render json: { conversation: { location: "canal", id: tool.root_recording.id } }, status: :created
      end

      # Renommer un canal : la règle de `tools#update` en v1 (membre du projet
      # ou admin du hub), pas sur un projet archivé (l'écran ne le propose pas).
      def rename_channel
        recording = requested_channel
        return render_error("forbidden", :forbidden) unless view.renamable_channel?(recording)

        name = params[:name].to_s.strip
        return render_error("name_required", :unprocessable_content) if name.blank?

        tool = recording.tool_instance
        return render_invalid(ActiveRecord::RecordInvalid.new(tool)) unless tool.update_instance({ name: name.first(80) })

        head :no_content
      end

      # Supprimer un canal (`CampfiresController#destroy`) : à la corbeille,
      # restaurable ; créateur du canal ou admin du hub, pas sur un projet archivé.
      def delete_channel
        recording = requested_channel
        return render_error("forbidden", :forbidden) unless view.deletable_channel?(recording)

        recording.trash!
        head :no_content
      end

      # Chercher dans une conversation (`MessagerieController#recherche`) : tous
      # les mots (accents et casse ignorés), « De : » parmi ceux qui ont écrit
      # ici, les 50 plus récents.
      def find_channel
        render json: view.search_query(requested_channel.recordable.lines, words: params[:q], de: params[:author])
      end

      # « Voir tous les fichiers » (`PingsController#files`, ISC-70) : les
      # fichiers postés dans la conversation, le plus récent d'abord.
      def ping_files
        render json: view.ping_files(requested_conversation)
      end

      def find_ping
        render json: view.search_query(requested_conversation.ping_messages, words: params[:q], de: params[:author])
      end

      private

      # `rich_body` (HTML de l'éditeur, comme le composer v1) ou `body` (texte) :
      # le modèle miroite le riche en texte, que lisent les mentions et Nova.
      def body
        return { body: "" } if empty_body?

        rich = params[:rich_body].to_s
        rich.present? ? { rich_body: rich } : { body: params[:body].to_s.strip }
      end

      # Les `signed_id` reçus, résolus en blobs à moi dans ce hub. Un refus
      # (autre personne, autre hub, octets jamais arrivés) répond 422 nommé.
      def requested_records
        ids = Array(params[:files]).compact_blank
        raise ApiDirectUpload::Refused, "too_many_files" if ids.size > MAX_FILES

        files = ids.map { |id| ApiDirectUpload.blob_for!(id, user: Current.user, hub: current_hub) }
        note = params[:voice_note].presence && ApiDirectUpload.blob_for!(params[:voice_note], user: Current.user, hub: current_hub)
        raise ApiDirectUpload::Refused, "voice_note_too_large" if note && note.byte_size > NOTE_MAX
        raise ApiDirectUpload::Refused, "too_large_total" if files.sum(&:byte_size) > TOTAL_MAX
        [ files, note ]
      end

      def refused_attachment(error)
        render_error(error.code, :unprocessable_content, max_bytes: ApiDirectUpload::MAX_BYTES, max_files: MAX_FILES,
                                                                 max_total_bytes: TOTAL_MAX, max_voice_note_bytes: NOTE_MAX)
      end

      def empty_body?
        rich = params[:rich_body].to_s
        return ActionText::Content.new(rich).to_plain_text.strip.blank? if rich.present?

        params[:body].to_s.strip.blank?
      end

      # « Envoyer aussi dans le canal » est coché sauf refus explicite, comme en v1.
      def in_thread(root)
        return {} unless root

        { thread_parent: root, also_in_channel: ActiveModel::Type::Boolean.new.cast(params[:also_in_channel]) != false }
      end

      def mentionable(item)
        { name: item[:name], insert: item[:insert], searched: item[:search], number: item[:count], label: item[:tag],
          kind: item[:user] ? "personne" : (item[:insert] == "canal" ? "canal" : "groupe") }
      end

      def view = @view ||= MessagingHub::ForApi.new(user: Current.user, hub: Current.hub)

      def projects_for_channel_scope
        Current.hub.projects.active.where(is_template: false)
               .where(id: ProjectMembership.where(user_id: Current.user.id).select(:project_id))
      end

      def requested_channel
        @requested_channel ||= begin
          recording = openable_recordings.where(recordable_type: "Campfire").where.not(status: "trashed").find(params[:id])
          raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(recording.tool_kind)

          recording
        end
      end

      def requested_conversation
        @requested_conversation ||= PingConversation.for_participant(Current.user, Current.hub).find(params[:id])
      end

      # Comme `MessagerieController#salon` : le marqueur, puis la boule de la My Bar.
      def mark_channel_read(recording)
        CampfireRead.touch_read(user: Current.user, campfire: recording.recordable)
        Notification.broadcast_count_to(Current.user, Current.hub)
      end
    end
  end
end
