module Api
  module V1
    # Base for all private-API controllers: JSON-only, Bearer-token auth,
    # mandatory hub scoping, consistent error envelope.
    class BaseController < ActionController::API
      # 2026-10-13 — the host of the signed file URLs (`FileDownload`): the API
      # builds absolute ActiveStorage URLs from the request, as the screen does.
      include ActiveStorage::SetCurrent
      # v2 — l'app React s'authentifie par le cookie de session de l'écran.
      include ActionController::Cookies

      # v2 : les corps riches rendus par ActionText (`body_html`) passent par
      # le renderer de l'écran, posé sur CETTE requête. Sans lui, un
      # `ActionController::API` retombe sur le renderer par défaut d'ActionText,
      # dont l'hôte est `example.org` : les images et pièces jointes du corps
      # pointaient ailleurs que sur l'app.
      around_action do |controller, action|
        ActionText::Content.with_renderer(ApplicationController.renderer.new(controller.request.env), &action)
      end

      before_action :authenticate_api_token!
      # v2 : la session du portail (membre, parfois sans `User`) n'entre que dans
      # les contrôleurs qui se déclarent pour l'espace membre. Placé JUSTE après
      # l'authentification : aucun autre garde ni action n'a tourné avant le refus.
      before_action :confine_member_session!
      before_action :set_api_hub
      before_action :confine_service_token!

      # 2026-10-18 — les scopes de SERVICE (`ApiToken::SERVICE_SCOPES`, ex.
      # `asbl:standing`) n'ouvrent QUE les contrôleurs qui les déclarent ici. Un
      # jeton qui ne porte que des scopes de service est refusé partout ailleurs —
      # y compris sur les routes qui ne demandent aucun scope et se contentent de
      # `require_api_admin!` (l'API ASBL) : sans cette garde, le jeton de remise
      # membre détenu par Semisto Terranova, émis par un admin, aurait lu toutes
      # les cotisations du hub, noms compris.
      class_attribute :service_scopes_served, instance_writer: false, default: [].freeze

      # v2 : L'ESPACE MEMBRE : vrai pour les contrôleurs écrits pour la session du
      # portail. Un contrôleur qui s'y déclare s'engage à ne lire l'identité que
      # par `current_member` et `impersonating?` (jamais `Current.user`, nil ici),
      # et à n'ouvrir que ce que le portail v1 ouvre au même membre. Le défaut est
      # le refus : un nouveau contrôleur d'équipe est fermé à la session du
      # portail sans qu'on ait à y penser.
      class_attribute :member_session_served, instance_writer: false, default: false

      # Le seul geste qu'une session du portail en prise d'identité garde : s'en aller.
      class_attribute :member_session_leave, instance_writer: false, default: false

      def self.serves_member_session!
        self.member_session_served = true
      end

      attr_reader :current_api_token

      rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
      rescue_from ActiveRecord::RecordInvalid, with: :render_invalid
      rescue_from ActionController::ParameterMissing, with: :render_param_missing

      # ISC-1072 (#1170) — l'écriture refusée sur un projet qu'on ne fait que
      # LIRE sort sous son propre code. 403 et non 404 : le projet existe pour ce
      # porteur de jeton, `GET` le lui rend en `writable: false` — un 404 serait
      # un mensonge sur ce qu'il vient de lire.
      rescue_from Project::ReadOnlyAccess, with: :render_read_only_project

      # Un corps que l'éditeur de l'écran ne sait pas garder (une vidéo, un cadre, une
      # pièce que `CorpsRicheAvecPieces` supprimerait) reste tel quel : l'écran le
      # montre en lecture seule, et l'écriture portée par la session de l'écran le
      # refuse (422 `body_not_editable`, `description_not_editable`,
      # `notes_not_editable`), au lieu d'écrire un corps abîmé. Un jeton Bearer écrit
      # le HTML qu'il veut, en connaissance de cause.
      class CorpsEnLectureSeule < StandardError
        attr_reader :code, :champ

        def initialize(code, field)
          @code = code
          @champ = field
          super(code)
        end
      end
      rescue_from CorpsEnLectureSeule do |e|
        render_error(e.code, :unprocessable_content, field: e.champ)
      end

      private

      # Lève `CorpsEnLectureSeule` quand `champ` est envoyé par l'écran alors que le
      # corps actuel (`rich_text`) n'est pas relisible par l'éditeur.
      def exiger_corps_relisible!(code, field, sent, rich_text)
        return unless sent && @current_api_token.is_a?(SessionApiToken)
        return if EditeurRiche.relisible_avec_pieces?(rich_text)

        raise CorpsEnLectureSeule.new(code, field)
      end

      def authenticate_api_token!
        raw = request.headers["Authorization"].to_s[/\ABearer (.+)\z/, 1]
        @current_api_token = raw ? ApiToken.authenticate(raw) : jeton_de_session
        return if performed?
        return render_error("unauthorized", :unauthorized) unless @current_api_token
        Current.user = @current_api_token.user
        Current.member = @current_api_token.member if @current_api_token.is_a?(MemberApiToken)
      end

      # Les cookies de l'écran : une prise d'identité du portail passe AVANT la
      # session d'équipe de l'admin (elle lit l'espace de la personne, en lecture
      # seule) ; sinon la session d'équipe gagne, puis la session du portail.
      # Pendant une prise d'identité d'ÉQUIPE (`impersonation_id`), la session
      # d'équipe est déjà celle de la personne : elle garde la main.
      def jeton_de_session
        takeover = member_api_token(prise_d_identite: true) if cookies.signed[:impersonation_id].blank?
        return takeover if takeover || performed?

        session_api_token || (member_api_token unless performed?)
      end

      # v2 : sans session d'équipe valide, la session du portail (cookie signé
      # `my_semisto_session`) ouvre l'API « membre seulement ». Une session
      # d'équipe valide gagne toujours : elle est la preuve d'un `User`, la
      # session du portail n'en élève jamais une autre. Même garde CSRF que la
      # session d'équipe : une écriture doit venir de la MÊME origine.
      def member_api_token(prise_d_identite: false)
        token = MemberApiToken.from_cookies(cookies)
        return unless token
        return if prise_d_identite && !token.impersonation?
        unless request.get? || request.head? || same_origin_request?
          render_error("cross_origin", :forbidden)
          return
        end
        token
      end

      def member_session? = @current_api_token.is_a?(MemberApiToken)

      # 403 `member_session_only` : la session du portail ne sert que l'espace membre.
      def confine_member_session!
        return if performed? || !member_session?
        return render_error("member_session_only", :forbidden) unless self.class.member_session_served

        # Une session du portail ouverte par PRISE D'IDENTITÉ (cookie dédié, posé
        # par le jeton d'un admin) lit seulement : aucun geste n'est fait « au nom
        # de » la personne, quel que soit le contrôleur et ce qu'il croit permettre.
        return unless @current_api_token.impersonation? && !(request.get? || request.head?)
        return if self.class.member_session_leave

        render_error("impersonation_refused", :forbidden, message: I18n.t("missions.impersonation_refused"))
      end

      # La fiche membre de la requête : celle de la session du portail, ou celle
      # du `User` de la session d'équipe (sa fiche liée, comme le portail).
      def current_member = Current.member || Current.user&.member

      # Au nom de qui un envoi direct se réserve et se réclame (`ApiDirectUpload`) :
      # le `User` d'une session d'équipe, sinon la fiche de la session du portail.
      def upload_owner = { user: Current.user, member: Current.member }

      # Ce qu'on passe aux modèles d'écran de l'espace membre (`MemberActor`) : le
      # `User` d'une session d'équipe (ses droits de hub comptent), sinon la fiche
      # de la session du portail. Jamais le `User` d'une fiche qui n'en a pas prouvé un.
      def member_actor = Current.user || Current.member

      # Une prise d'identité en cours : celle de l'équipe (`ImpersonationSession`)
      # ou celle du portail (cookie de prise d'identité d'une session membre).
      def impersonating? = Current.impersonation.present? || (member_session? && @current_api_token.impersonation?)

      # Un geste d'argent d'une inscription (encaisser, lien de paiement, remboursement) ne se fait pas « au nom de »
      # quelqu'un : pendant une prise d'identité, 403 `impersonation_refused`, la lecture reste ouverte.
      def refuse_impersonation_for_payments!
        return if performed? || !impersonating?

        render_error("impersonation_refused", :forbidden, message: I18n.t("academio.payments.impersonation_refused"))
      end

      # Une session « de l'écran » (cookie, même origine), par opposition à un
      # jeton Bearer : celle de l'équipe ou celle du portail.
      def screen_session? = @current_api_token.is_a?(SessionApiToken) || member_session?

      # v2 — sans en-tête Bearer, la session web (cookie signé `session_id`, le même
      # que l'écran) vaut jeton. Une écriture portée par le cookie doit venir de la
      # MÊME origine : c'est la garde CSRF de l'API, qui n'a pas de jeton de
      # formulaire. Un navigateur envoie toujours `Origin` sur un POST/PATCH/DELETE
      # (fetch compris) ; son absence ou une autre origine est refusée.
      def session_api_token
        id = cookies.signed[:session_id]
        return unless id && (session = Session.find_by(id: id))
        unless request.get? || request.head? || same_origin_request?
          render_error("cross_origin", :forbidden)
          return
        end
        Current.session = session
        Current.impersonation = impersonation_for(session)
        SessionApiToken.new(session, hub_choisi: request.session[:hub_id])
      end

      # ISC-239 — pendant une impersonation, le cookie `session_id` est celui de
      # la cible ; le cookie `impersonation_id` désigne la ligne de journal qui la
      # gouverne. Comme l'écran (`Authentication#resume_impersonation`), on la
      # reprend pour que chaque écriture faite par l'API garde son acteur réel.
      def impersonation_for(session)
        id = cookies.signed[:impersonation_id]
        imp = id && ImpersonationSession.open.find_by(id: id)
        imp if imp && imp.target_user_id == session.user_id
      end

      def same_origin_request?
        request.headers["Origin"].present? && request.headers["Origin"] == request.base_url
      end

      # Resolve the hub from X-Hub-Id (or the token's default hub), validated
      # against the user's memberships. This is the API-side isolation guard.
      def set_api_hub
        return if performed?
        return set_member_session_hub if member_session?
        hub_id = request.headers["X-Hub-Id"].presence || @current_api_token.hub_id
        membership = Current.user.memberships.find_by(hub_id: hub_id) if hub_id
        return render_error("hub_required", :unprocessable_content) unless membership
        Current.hub = membership.hub
      end

      # La session du portail n'a pas de rattachement d'équipe : son hub est, au
      # mieux, un hub où la FICHE a une adhésion (X-Hub-Id, sinon le premier),
      # jamais un autre. Elle n'en a pas forcément (porteur de jardin) : alors nil.
      def set_member_session_hub
        hubs = @current_api_token.hubs
        chosen = request.headers["X-Hub-Id"].presence
        Current.hub = (chosen ? hubs.find_by(id: chosen) : hubs.order(:id).first)
        render_error("hub_required", :unprocessable_content) if chosen && Current.hub.nil?
      end

      def current_hub = Current.hub
      def hub_projects = Project.in_hub(Current.hub)

      # ISC-374 — ce que le porteur du jeton a le droit de voir. `hub_projects`
      # ne dit que « dans ce hub » : il ne suffit à aucun contrôleur qui expose du
      # contenu, puisqu'un projet `invite_only` appartient au hub sans être ouvert
      # à tous ses membres. Toute lecture ou écriture de contenu passe par l'un de
      # ces deux scopes — l'API ne donne jamais plus que l'UI au même utilisateur.
      def accessible_projects = Project.accessible_to(Current.user, Current.hub)
      def visible_recordings = Recording.visible_to(Current.user, Current.hub)

      # #1170 (ISC-1071/1076) — la LECTURE ouverte du hub, à côté de la spine et
      # jamais dedans. `GET /projects?scope=hub` et `GET /projects/{id}` d'un
      # projet simplement lisible passent par ici ; toute écriture reste bornée
      # par `accessible_projects` et par la garde du modèle.
      def openable_projects = Project.openable_by(Current.user, Current.hub)
      def openable_recordings = Recording.openable_by(Current.user, Current.hub)

      # ISC-225/372/373 — refuse la requête si le token ne porte pas le scope requis
      # **ou si son porteur n'a pas le droit correspondant**. `ApiToken#scope?`
      # intersecte les deux à chaque appel : un jeton `administratio` émis par un
      # membre sans grant est inerte, et retirer le grant referme le jeton à la
      # requête suivante sans qu'on ait à le révoquer.
      def require_scope!(scope)
        return if performed?
        # L'espace membre : `projecto` y dit « la personne a une fiche, ici », ce
        # que la porte du portail a déjà établi. Aucune autre lentille ne passe.
        return if member_session? && scope.to_s == "projecto" && self.class.member_session_served
        return if @current_api_token.scope?(scope, Current.hub)
        render_error("insufficient_scope", :forbidden, required: scope.to_s)
      end

      def confine_service_token!
        return if performed? || @current_api_token.nil?
        carried = Array(@current_api_token.scopes).map(&:to_s)
        return unless carried.any? && (carried - ApiToken::SERVICE_SCOPES).empty?
        return if carried.intersect?(service_scopes_served)
        render_error("insufficient_scope", :forbidden)
      end

      # Un geste réservé à l'écran (l'argent qui part, une archive, un accès) :
      # refusé à un jeton Bearer, 403 `screen_only`. Seule la session de l'écran passe.
      def require_screen!
        return if performed?
        render_error("screen_only", :forbidden) unless screen_session?
      end

      # ISC-202 — opérations réservées aux admins du hub courant.
      def require_api_admin!
        return if performed?
        membership = Current.user.memberships.find_by(hub_id: Current.hub&.id)
        render_error("forbidden", :forbidden) unless membership&.admin?
      end

      def render_error(code, status, **extra)
        render json: { error: { code: code, **extra } }, status: status
      end

      def render_not_found = render_error("not_found", :not_found)

      # Le Playbook, en LECTURE : une page non publiée ne se lit que si l'on en
      # est éditeur (`PlaybookPage#visible_to?`). Une seule règle pour tout geste
      # de lecture sur un recording (`recordings#garde_du_playbook`, `gestures`) :
      # sans elle, un geste polymorphe contournerait la garde. Vrai hors Playbook.
      def playbook_lisible?(recording)
        return true unless recording&.recordable_type == "PlaybookPage"

        recording.recordable.visible_to?(Current.user)
      end

      # 403 forbidden (comme la garde de `recordings`) quand `playbook_lisible?` est faux.
      def garde_lecture_du_playbook(recording)
        return true if playbook_lisible?(recording)

        render_error("forbidden", :forbidden, type: recording.recordable_type)
        false
      end
      def render_read_only_project = render_error("read_only_project", :forbidden)
      def render_param_missing(e) = render_error("param_missing", :bad_request, param: e.param)

      # #704 — un invariant de spine nommé sort sous SON code, pas sous le
      # `invalid` fourre-tout : un client qui reçoit `participant_already_registered`
      # sait quoi proposer (reprendre l'inscription existante) là où « invalid »
      # ne lui laisse qu'un message français à afficher. Le registre est explicite
      # (`Recording::ERROR_CODES`) — tout le reste garde le comportement d'avant.
      def render_invalid(e)
        code = spine_error_code(e.record)
        return render_error(code.to_s, :unprocessable_content) if code
        render_error("invalid", :unprocessable_content, messages: e.record.errors.full_messages)
      end

      def spine_error_code(record)
        return nil unless record.is_a?(Recording)
        record.errors.details.values.flatten.filter_map { |d| d[:error] }
              .find { |type| Recording::ERROR_CODES.include?(type) }
      end
    end
  end
end
