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
      rescue_from ApiDirectUpload::Refused, with: :piece_refusee
      # « … écrit » : le client signale au plus toutes les 3 s ; au-delà de 30
      # signaux par minute et par personne, c'est un script, pas une frappe.
      rate_limit to: 30, within: 1.minute, only: %i[ecrit_salon ecrit_ping], store: Messagerie::Ecrit::Cadence, name: "ecrit",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("too_many_requests", :too_many_requests) }

      # Au plus autant de fichiers par envoi (la v1 n'en limite aucun ; une
      # borne évite qu'une requête crée des centaines de lignes d'un coup).
      FICHIERS_MAX = 20
      # Le sélecteur de personnes : assez pour un hub entier, borné quand même.
      PERSONNES_MAX = 200
      # Et autant d'octets par message, tous fichiers compris ; une note vocale
      # (quelques minutes d'Opus) reste bien en dessous de sa propre borne.
      TOTAL_MAX = 200.megabytes
      NOTE_MAX = 25.megabytes

      def index
        render json: { messagerie: vue.sommaire }
      end

      def salon
        render json: vue.salon(salon_demande, avant: params[:before].presence)
      end

      def ping
        render json: vue.ping(conversation_demandee, avant: params[:before].presence)
      end

      # Fichiers et note vocale : des `signed_id` de `POST /direct_uploads`,
      # réservés par MOI pour CE hub (`ApiDirectUpload.blob_for!`) ; un autre
      # `signed_id` n'attache rien. Un message part avec ses fichiers seuls.
      def ecrire_salon
        recording = salon_demande
        fichiers, note = pieces_demandees
        return render_error("body_required", :unprocessable_content) if corps_vide? && fichiers.empty? && note.nil?

        # Répondre en citant : la ligne citée est cherchée DANS ce salon, comme
        # en v1 (`CampfireLinesController#create`) ; un id d'ailleurs ne cite rien.
        lignes = recording.recordable.lines
        cite = lignes.find_by(id: params[:reply_to_id].presence)
        # #1444, répondre dans un fil : la racine est cherchée DANS ce salon
        # (un id d'ailleurs est un 404, comme en v1).
        racine = lignes.find(params[:thread_parent_id]) if params[:thread_parent_id].present?
        # Une ligne ne porte qu'UN fichier, comme en v1 : le premier part avec
        # le texte et la note, chacun des suivants devient sa propre ligne.
        ligne = lignes.new(creator: Current.user, **corps, reply_to: cite, **dans_le_fil(racine))
        ligne.voice_note.attach(note) if note
        ligne.attachment.attach(fichiers.first) if fichiers.any?
        CampfireLine.transaction do
          ligne.save!
          fichiers.drop(1).each do |blob|
            suivante = lignes.new(creator: Current.user, **dans_le_fil(racine), suite_d_envoi: true)
            suivante.attachment.attach(blob)
            suivante.save!
          end
        end
        marquer_salon_lu(recording)
        ThreadRead.marquer!(user: Current.user, root: ligne.racine_du_fil) if racine
        render json: { message: vue.message(ligne) }, status: :created
      end

      def ecrire_ping
        conversation = conversation_demandee
        fichiers, note = pieces_demandees
        return render_error("body_required", :unprocessable_content) if corps_vide? && fichiers.empty? && note.nil?

        messages = conversation.ping_messages
        cite = messages.find_by(id: params[:reply_to_id].presence)
        racine = messages.find(params[:thread_parent_id]) if params[:thread_parent_id].present?
        message = messages.new(creator: Current.user, **corps, reply_to: cite, **dans_le_fil(racine))
        message.files.attach(fichiers) if fichiers.any?
        message.voice_note.attach(note) if note
        message.save!
        conversation.mark_read_for(Current.user)
        ThreadRead.marquer!(user: Current.user, root: message.racine_du_fil) if racine
        render json: { message: vue.message(message) }, status: :created
      end

      # Le panneau d'un fil (#1444) : la racine cherchée DANS la conversation.
      # Lire ne marque rien : `POST …/threads/:fil/read` le fait.
      def fil_salon
        render json: vue.fil(salon_demande, params[:fil])
      end

      def fil_ping
        render json: vue.fil(conversation_demandee, params[:fil])
      end

      def lire_fil_salon
        ThreadRead.marquer!(user: Current.user, root: salon_demande.recordable.lines.find(params[:fil]).racine_du_fil)
        head :no_content
      end

      def lire_fil_ping
        ThreadRead.marquer!(user: Current.user, root: conversation_demandee.ping_messages.find(params[:fil]).racine_du_fil)
        head :no_content
      end

      # Les personnes à qui je peux écrire dans ce hub, comme le sélecteur v1
      # (`pings/_composer`) : `User.pingable_by` (admin : tout le hub ; sinon
      # celles de mes projets, les admins et Nova). `q` filtre par le nom.
      def personnes
        portee = User.pingable_by(Current.user, Current.hub)
        if params[:q].present?
          # Accents et casse ignorés, comme le filtre de l'écran : « elodie » trouve Élodie.
          portee = portee.where(*Recording.ilike_unaccent(User::NOM_COMPLET_SQL, params[:q]))
        end
        render json: { personnes: portee.limit(PERSONNES_MAX).map { |u| { id: u.id, name: u.full_name, en_ligne: u.en_ligne? } } }
      end

      # Ouvrir un message direct avec une ou plusieurs personnes (`PingsController#create`) :
      # la conversation qui réunit EXACTEMENT ces personnes et moi, si elle
      # existe, sinon une neuve. Chacune doit être de `User.pingable_by` (403
      # sinon, comme `POST /pings`) ; `name` nomme un groupe.
      def ouvrir_ping
        ids = Array(params[:user_ids]).map(&:to_i).reject(&:zero?).uniq - [ Current.user.id ]
        return render_error("pick_someone", :unprocessable_content) if ids.empty?

        autres = User.pingable_by(Current.user, Current.hub).where(id: ids).to_a
        return render_error("users_not_pingable", :forbidden) if autres.size != ids.size

        conversation = PingConversation.one_on_one(hub: Current.hub, users: [ Current.user, *autres ])
        conversation.update!(name: params[:name].to_s.strip.first(80)) if params[:name].present?
        render json: { conversation: { lieu: "direct", id: conversation.id } }, status: :created
      end

      # La sourdine (#1447), propre à moi : même résolution que pour LIRE la
      # conversation (`MessagerieController#sourdine`), sinon 404.
      def sourdine_salon
        ChannelMute.mute!(Current.user, salon_demande.recordable)
        head :no_content
      end

      def reactiver_salon
        ChannelMute.unmute!(Current.user, salon_demande.recordable)
        head :no_content
      end

      def sourdine_ping
        ChannelMute.mute!(Current.user, conversation_demandee)
        head :no_content
      end

      def reactiver_ping
        ChannelMute.unmute!(Current.user, conversation_demandee)
        head :no_content
      end

      # Les favoris (2026-12-23), propres à moi, sur ce que je peux lire (sinon
      # 404). Un canal archivé reste ce qu'il est : on ne l'y range pas.
      def favori_salon
        recording = salon_demande
        return render_error("archived_channel", :unprocessable_content) if recording.bucket.archived?

        ChannelFavorite.add!(Current.user, recording.recordable)
        head :no_content
      end

      def retirer_favori_salon
        ChannelFavorite.remove!(Current.user, salon_demande.recordable)
        head :no_content
      end

      def favori_ping
        ChannelFavorite.add!(Current.user, conversation_demandee)
        head :no_content
      end

      def retirer_favori_ping
        ChannelFavorite.remove!(Current.user, conversation_demandee)
        head :no_content
      end

      # « En ligne » (`PresencesController#create`) : le battement d'un écran
      # visible, puis lesquelles des personnes affichées sont en ligne, parmi
      # les membres de CE hub seulement (un id d'ailleurs n'apprend rien).
      def presence
        Current.user.record_seen!(throttle: User::PRESENCE_THROTTLE)
        ids = Array(params[:ids]).map(&:to_i).uniq.first(200)
        render json: { en_ligne: ids.empty? ? [] : Current.hub.users.en_ligne.where(id: ids).pluck(:id) }
      end

      # La vue « Fils » : ceux que je suis dans ce hub, avec leurs non-lus.
      def fils
        render json: { fils: vue.fils }
      end

      def lire_salon
        marquer_salon_lu(salon_demande)
        head :no_content
      end

      def lire_ping
        conversation_demandee.mark_read_for(Current.user)
        head :no_content
      end

      # Les personnes (et groupes, et « @canal » dans un salon) qu'on peut citer
      # ici : la pièce du typeahead v1 (`MentionsController`, même objet).
      def mentionnables_salon
        recording = visible_recordings.where(recordable_type: "Campfire").where.not(status: "trashed").find(params[:id])
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(recording.tool_kind)

        render json: { mentionnables: Mentions::PieceDeChat.new(hub: Current.hub, personnes: recording.bucket.members, canal: true).items.map { mentionnable(_1) } }
      end

      # Who is in this channel: the human members of its project, the people
      # who receive its messages, with their presence (online first is the
      # screen's choice). Same visibility as the mentionables: 404 otherwise.
      def membres_salon
        recording = visible_recordings.where(recordable_type: "Campfire").where.not(status: "trashed").find(params[:id])
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(recording.tool_kind)

        membres = recording.bucket.members.where(kind: "human").to_a.sort_by { I18n.transliterate(_1.full_name.to_s).downcase }
        en_ligne = Current.hub.users.en_ligne.where(id: membres.map(&:id)).pluck(:id).to_set
        render json: { membres: membres.map { |u| { id: u.id, name: u.full_name, en_ligne: en_ligne.include?(u.id), moi: u.id == Current.user.id } } }
      end

      def mentionnables_ping
        personnes = conversation_demandee.participants
        render json: { mentionnables: Mentions::PieceDeChat.new(hub: Current.hub, personnes: personnes).items.map { mentionnable(_1) } }
      end

      # « … écrit » (`MessagerieController#ecrit`, même règle : `Messagerie::Ecrit`) :
      # les abonnés du salon, les participants de la conversation, au plus une
      # fois toutes les trois secondes. Rien n'est enregistré.
      def ecrit_salon
        salon = salon_demande
        Messagerie::Ecrit.signaler!(auteur: Current.user, hub: Current.hub, lieu: "canal", id: salon.id,
                                    destinataires: User.where(id: salon.subscriptions.select(:user_id)))
        head :no_content
      end

      def ecrit_ping
        conversation = conversation_demandee
        Messagerie::Ecrit.signaler!(auteur: Current.user, hub: Current.hub, lieu: "direct", id: conversation.id,
                                    destinataires: conversation.participants)
        head :no_content
      end

      # Créer un canal (`MessagingChannelsController`) : les projets proposés
      # sont ceux dont je suis MEMBRE (actifs, hors modèles), et le canal est un
      # salon Chat du projet (`install_tool!`), comme en v1.
      def projets_pour_canal
        render json: { offert: Tool.hub_offers?("campfire", Current.hub),
                       projets: projets_pour_canal_scope.order(:name).map { |p| { id: p.id, name: p.name } } }
      end

      def creer_salon
        return render_error("tool_disabled", :forbidden) unless Tool.hub_offers?("campfire", Current.hub)

        projet = projets_pour_canal_scope.find_by(id: params[:project_id])
        nom = params[:name].to_s.strip
        return render_error("project_required", :unprocessable_content) if projet.nil?
        return render_error("name_required", :unprocessable_content) if nom.blank?

        # Un canal ajouté à un chat éteint le rallume ; un projet sans salon
        # ne reçoit pas « Général » en plus (v1, à l'identique).
        projet.enable_chat!(creator: Current.user) if projet.salons.any? && !projet.chat_enabled?
        outil = projet.install_tool!(kind: "campfire", name: nom.first(80), creator: Current.user)
        render json: { conversation: { lieu: "canal", id: outil.root_recording.id } }, status: :created
      end

      # Renommer un canal : la règle de `tools#update` en v1 (membre du projet
      # ou admin du hub), pas sur un projet archivé (l'écran ne le propose pas).
      def renommer_salon
        recording = salon_demande
        return render_error("forbidden", :forbidden) unless vue.canal_renommable?(recording)

        nom = params[:name].to_s.strip
        return render_error("name_required", :unprocessable_content) if nom.blank?

        outil = recording.tool_instance
        return render_invalid(ActiveRecord::RecordInvalid.new(outil)) unless outil.update_instance({ name: nom.first(80) })

        head :no_content
      end

      # Supprimer un canal (`CampfiresController#destroy`) : à la corbeille,
      # restaurable ; créateur du canal ou admin du hub, pas sur un projet archivé.
      def supprimer_salon
        recording = salon_demande
        return render_error("forbidden", :forbidden) unless vue.canal_supprimable?(recording)

        recording.trash!
        head :no_content
      end

      # Chercher dans une conversation (`MessagerieController#recherche`) : tous
      # les mots (accents et casse ignorés), « De : » parmi ceux qui ont écrit
      # ici, les 50 plus récents.
      def chercher_salon
        render json: vue.recherche(salon_demande.recordable.lines, mots: params[:q], de: params[:author])
      end

      # « Voir tous les fichiers » (`PingsController#files`, ISC-70) : les
      # fichiers postés dans la conversation, le plus récent d'abord.
      def fichiers_ping
        render json: vue.fichiers_ping(conversation_demandee)
      end

      def chercher_ping
        render json: vue.recherche(conversation_demandee.ping_messages, mots: params[:q], de: params[:author])
      end

      private

      # `rich_body` (HTML de l'éditeur, comme le composer v1) ou `body` (texte) :
      # le modèle miroite le riche en texte, que lisent les mentions et Nova.
      def corps
        return { body: "" } if corps_vide?

        riche = params[:rich_body].to_s
        riche.present? ? { rich_body: riche } : { body: params[:body].to_s.strip }
      end

      # Les `signed_id` reçus, résolus en blobs à moi dans ce hub. Un refus
      # (autre personne, autre hub, octets jamais arrivés) répond 422 nommé.
      def pieces_demandees
        ids = Array(params[:files]).compact_blank
        raise ApiDirectUpload::Refused, "too_many_files" if ids.size > FICHIERS_MAX

        fichiers = ids.map { |id| ApiDirectUpload.blob_for!(id, user: Current.user, hub: current_hub) }
        note = params[:voice_note].presence && ApiDirectUpload.blob_for!(params[:voice_note], user: Current.user, hub: current_hub)
        raise ApiDirectUpload::Refused, "voice_note_too_large" if note && note.byte_size > NOTE_MAX
        raise ApiDirectUpload::Refused, "too_large_total" if fichiers.sum(&:byte_size) > TOTAL_MAX
        [ fichiers, note ]
      end

      def piece_refusee(erreur)
        render_error(erreur.code, :unprocessable_content, max_bytes: ApiDirectUpload::MAX_BYTES, max_files: FICHIERS_MAX,
                                                                 max_total_bytes: TOTAL_MAX, max_voice_note_bytes: NOTE_MAX)
      end

      def corps_vide?
        riche = params[:rich_body].to_s
        return ActionText::Content.new(riche).to_plain_text.strip.blank? if riche.present?

        params[:body].to_s.strip.blank?
      end

      # « Envoyer aussi dans le canal » est coché sauf refus explicite, comme en v1.
      def dans_le_fil(racine)
        return {} unless racine

        { thread_parent: racine, also_in_channel: ActiveModel::Type::Boolean.new.cast(params[:also_in_channel]) != false }
      end

      def mentionnable(item)
        { nom: item[:name], inserer: item[:insert], cherche: item[:search], nombre: item[:count], etiquette: item[:tag],
          genre: item[:user] ? "personne" : (item[:insert] == "canal" ? "canal" : "groupe") }
      end

      def vue = @vue ||= Messagerie::PourLApi.new(user: Current.user, hub: Current.hub)

      def projets_pour_canal_scope
        Current.hub.projects.active.where(is_template: false)
               .where(id: ProjectMembership.where(user_id: Current.user.id).select(:project_id))
      end

      def salon_demande
        @salon_demande ||= begin
          recording = openable_recordings.where(recordable_type: "Campfire").where.not(status: "trashed").find(params[:id])
          raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(recording.tool_kind)

          recording
        end
      end

      def conversation_demandee
        @conversation_demandee ||= PingConversation.for_participant(Current.user, Current.hub).find(params[:id])
      end

      # Comme `MessagerieController#salon` : le marqueur, puis la boule de la My Bar.
      def marquer_salon_lu(recording)
        CampfireRead.touch_read(user: Current.user, campfire: recording.recordable)
        Notification.broadcast_count_to(Current.user, Current.hub)
      end
    end
  end
end
