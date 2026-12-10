module Api
  module V1
    # Les projets sont la colonne vertébrale : tout recording vit dans un projet, et
    # `POST /recordings` exige un `project_id`. Sans cet endpoint, un agent externe ne
    # peut ni retrouver un projet par son nom, ni en créer un (#344).
    #
    # Visibilité : la MÊME règle que l'accueil web — un projet `invite_only` dont on
    # n'est pas membre n'est pas listé (sauf admin du hub). L'API ne donne pas plus que
    # l'UI au même utilisateur.
    class ProjectsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        phases = requested_phases if params[:design_phase].present?
        return if performed?
        requested_scope
        return if performed?

        scope = index_scope.with_rich_text_description.includes(:pole, :folder, :members, project_holders: :contact)
        scope = scope.where("projects.name ILIKE ?", "%#{Project.sanitize_sql_like(params[:q].to_s.strip)}%") if params[:q].present?
        scope = scope.where(status: params[:status]) if params[:status].present?
        scope = scope.where(design_phase: phases) if phases

        render json: ProjectResource.new(scope.order(:name)).serialize
      end

      # #1170 (ISC-1076) — 200 EN LECTURE sur un projet du hub dont on n'est pas
      # membre, avec `writable: false`. L'ÉCRITURE, elle, n'a pas bougé : `update`
      # passe toujours par `find_writable_project` (la spine), et toute écriture
      # sur le CONTENU bute sur `Project::ReadOnlyAccess` → 403 `read_only_project`.
      # 404 reste la réponse d'un projet d'un AUTRE hub (ISC-4) : `openable_projects`
      # est borné au hub courant, l'isolation ne bouge pas.
      def show
        render json: ProjectResource.new(openable_projects.find(params[:id])).serialize
      end

      def create
        # #731 — le QG ne se crée pas par l'API : il naît de `Hub#ensure_hq!`,
        # unique par hub. Refus franc plutôt que retombée silencieuse.
        return render_error("hq_reserved", :unprocessable_content) if params[:kind].to_s == "hq"
        # ISC-1131 — le projet du Terranova Builder non plus : il est le
        # singleton GLOBAL du produit, composé par `Project.builder`.
        return render_error("builder_reserved", :unprocessable_content) if params[:kind].to_s == "builder"
        # Une formation naît depuis Academy, comme en v1 (`projects#new` ne
        # propose « Formation » que depuis la lentille Academio) : il faut en
        # porter le droit.
        if params[:kind].to_s == "academy" && !@current_api_token.scope?(:academio, Current.hub)
          return render_error("academy_from_academy", :forbidden)
        end
        # Pas de garde du suivi du temps ICI : à la création, tout membre coche
        # les timesheets (Michael, 2026-10-28, `projects/new` en v1). Basculer
        # ensuite reste un geste d'admin du hub (`update`).

        attributs = project_params.to_h
        # La description garde ses fichiers joints comme à la correction : un
        # fichier neuf est le mien et celui de ce hub, un sgid n'entre jamais.
        if attributs[:description].present?
          attributs[:description] = CorpsRicheAvecPieces.resoudre(attributs[:description].to_s, user: Current.user, hub: Current.hub)
        end
        project = current_hub.projects.new(attributs.merge(creator: Current.user))
        project.save!
        project.project_memberships.find_or_create_by!(user: Current.user)
        install_tools(project)

        render json: ProjectResource.new(project.reload).serialize, status: :created
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content, field: "description")
      end

      # Un projet se corrige et s'archive — la reprise Notion en a besoin pour ranger
      # un design clos hors des listes vivantes sans effacer son histoire (ISC-580).
      # `status` n'accepte QUE `active` et `archived` : la corbeille reste un geste
      # d'écran, avec sa confirmation. Une API qui sait jeter en masse est une API
      # qui jettera en masse.
      ARCHIVABLE_STATUSES = %w[active archived].freeze

      def update
        project = find_writable_project
        # C0 (v2 access model): the settings belong to the project's admins (and
        # the hub's). The design fields keep the screen's door
        # (`Projects::DesignsController`: any writer, `MEMBER_FIELDS`), and the
        # design coordination of #1059 its own, bounded below
        # (`ensure_design_fields_allowed!`).
        coordination = ConceptionWriteAccess.new(user: Current.user, hub: Current.hub, design_id: project.id).coordination_only?
        design_only = update_params.keys.any? && (update_params.keys.map(&:to_s) - ConceptionWriteAccess::MEMBER_FIELDS).empty?
        unless project.manageable_by?(Current.user) || coordination || design_only
          return render_error("project_admins_only", :forbidden)
        end
        # Qui peut écrire le projet n'en change pas l'accès par un jeton : la bascule
        # est un geste de l'écran, comme `PATCH /my/projects/:id/people/access`.
        if params.key?(:access)
          require_screen!
          return if performed?
        end
        # #731 — même refus qu'à la création : un client qui envoie `kind: hq`
        # doit l'entendre, pas voir son paramètre ignoré en silence.
        return render_error("hq_reserved", :unprocessable_content) if params[:kind].to_s == "hq"
        return render_error("builder_reserved", :unprocessable_content) if params[:kind].to_s == "builder"
        # ISC-1131 — et il ne s'archive ni ne se jette, par aucune porte. La
        # garde vit au MODÈLE (`Project::BuilderProtege`, validation
        # `builder_reste_actif`) ; ici on la NOMME plutôt que de laisser sortir
        # un « invalid » qui n'apprendrait rien au client.
        if project.builder? && params.key?(:status) && params[:status].to_s != "active"
          return render_error("builder_protected", :unprocessable_content)
        end
        # Le QG et le Builder restent ouverts à tout le hub (`force_hq_all_access`
        # le remet au modèle) : un client qui demande « sur invitation » doit
        # l'entendre, pas recevoir un 200 qui n'a rien changé.
        if params.key?(:access) && params[:access].to_s != "all_access" && (project.hq? || project.builder?)
          return render_error(project.hq? ? "hq_access_fixed" : "builder_access_fixed", :unprocessable_content, field: "access")
        end
        return refuse_time_tracking if time_tracking_refused?
        # Mis en avant sur l'accueil de TOUT le hub : un geste d'admin, refusé en
        # le nommant comme le suivi du temps — jamais avalé en silence.
        return render_error("featured_admin_only", :forbidden) if params.key?(:featured) && !hub_admin?

        if params.key?(:status) && !ARCHIVABLE_STATUSES.include?(params[:status].to_s)
          return render_error("status_not_settable", :unprocessable_content, status: params[:status])
        end

        # #1159 — UNE SEULE PORTE POUR LA PHASE. `design_phase` en attribut brut
        # sautait la transition : pas de `PhaseTransition` composée, pas de note,
        # pas d'événement d'activité, pas de gabarit de to-dos. L'historique du
        # chantier avait des trous que personne ne pouvait expliquer. La phase se
        # pose encore à la CRÉATION (elle n'a rien à historiser) ; après, elle se
        # franchit — `POST /projects/{id}/phase_transitions`.
        if params.key?(:design_phase)
          return render_error("use_phase_transitions", :unprocessable_content,
                              route: "POST /api/v1/projects/#{project.id}/phase_transitions")
        end

        return unless ensure_design_fields_allowed!(project)

        # L'image du projet (v1 `projects#edit`, ISC-596) : `icon` = le signed_id
        # d'un envoi direct réservé par MOI pour CE hub, `remove_icon` = retour à
        # la pastille d'initiale. Un geste de réglage : les admins du projet et du
        # hub seulement, même quand le reste du corps est un champ du design.
        if (params.key?(:icon) || params.key?(:remove_icon)) && !project.manageable_by?(Current.user)
          return render_error("project_admins_only", :forbidden)
        end
        if params[:icon].present? && params[:remove_icon].present? && ActiveModel::Type::Boolean.new.cast(params[:remove_icon])
          return render_error("icon_conflict", :unprocessable_content)
        end
        attributs = update_params.to_h
        # Ranger le projet (v1 : le select « Dossier » des réglages) : le dossier se cherche DANS le hub
        # courant, l'id d'un autre hub est un 404 et ne range rien ; un identifiant vide sort le projet de son dossier.
        # C'est un réglage : les admins du projet et du hub seulement, comme le select de la v1 (`gerer`).
        if attributs.key?("folder_id")
          return render_error("project_admins_only", :forbidden) unless project.manageable_by?(Current.user)

          attributs["folder_id"] = attributs["folder_id"].present? ? Current.hub.folders.find(attributs["folder_id"]).id : nil
        end
        exiger_corps_relisible!("description_not_editable", "description", attributs.key?(:description), project.description)
        # La description garde ses fichiers joints (l'éditeur de l'app) : les pièces
        # gardées, neuves ou retirées passent par la même porte que les messages.
        if attributs[:description].present?
          @champ_refuse = "description"
          attributs[:description] = CorpsRicheAvecPieces.resoudre(attributs[:description].to_s, user: Current.user, hub: Current.hub,
                                                                  existants: CorpsRicheAvecPieces.sgids_de(project.description))
        end
        @champ_refuse = "icon"
        attributs[:icon] = ApiDirectUpload.blob_for!(params[:icon], user: Current.user, hub: Current.hub) if params[:icon].present?
        retirer_image = ActiveModel::Type::Boolean.new.cast(params[:remove_icon]) && project.icon.attached?

        ancien_nom = project.name
        project.update!(attributs)
        project.icon.purge if retirer_image
        # Parité interface ↔ API — le renommage laisse sa trace dans l'activité,
        # comme à l'écran (`Project#record_rename!`, `project_renamed`).
        project.record_rename!(from: ancien_nom, actor: Current.user)
        render json: ProjectResource.new(project.reload).serialize
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content, field: @champ_refuse || "icon")
      end

      private

      # #1138 : BASCULER LE SUIVI DU TEMPS EST UN GESTE D'ADMIN, et l'API le DIT.
      #
      # La garde ne vaut que pour `update` (PATCH) : à la création, tout membre
      # coche les timesheets, comme le formulaire v1 `projects/new`. Côté web,
      # `projects_controller.rb#update` retire le champ du `permit` pour un
      # non-admin, faute de bascule à l'écran. Une cliente de l'API n'a pas de
      # formulaire : un champ avalé en silence lui ferait croire que le projet est
      # devenu pointable. Elle reçoit un refus nommé, dans le style des codes
      # existants (`hq_reserved`, `status_not_settable`).
      def time_tracking_refused? = params.key?(:time_tracking_enabled) && !hub_admin?

      def refuse_time_tracking = render_error("time_tracking_admin_only", :forbidden)

      def hub_admin? = Current.user.memberships.find_by(hub_id: Current.hub&.id)&.admin?

      # #1159 — CE QU'UN COORDINATEUR ÉCRIT ICI, ET RIEN DE PLUS.
      #
      # Exactement la règle de `Projects::DesignsController` (mêmes constantes,
      # même refus explicite) : un porteur du grant `conceptio` non membre du
      # projet note la PROCHAINE ÉTAPE — la décision de réunion — et rien
      # d'autre. La surface du terrain, la date d'arrivée, le nom, le statut sont
      # des faits du chantier, écrits par ses membres.
      #
      # Le refus est explicite plutôt que silencieux : un `permit` qui laisse
      # tomber la clé rendrait un 200 satisfait sur une écriture ignorée.
      def ensure_design_fields_allowed!(project)
        access = ConceptionWriteAccess.new(user: Current.user, hub: Current.hub, design_id: project.id)
        return true unless access.coordination_only?

        refuses = update_params.keys.map(&:to_s) - ConceptionWriteAccess::COORDINATION_FIELDS
        return true if refuses.empty?

        render_error("coordination_read_only", :forbidden, fields: refuses)
        false
      end

      # `?design_phase=reception,offer` reconstitue la liste « Demandes » sans
      # charger tout le hub. Une phase inconnue est refusée, jamais ignorée : un
      # filtre qui se tait rend une liste vide qu'on lit comme « rien à traiter ».
      # `reception` couvre aussi les designs sans phase (imports legacy), comme le
      # scope `design_requests` et l'écran qui en dérive.
      def requested_phases
        phases = params[:design_phase].to_s.split(",").map(&:strip).reject(&:blank?)
        unknown = phases - Project::DESIGN_PHASES
        if unknown.any?
          render_error("design_phase_unknown", :unprocessable_content,
                       design_phase: unknown, known: Project::DESIGN_PHASES)
          return nil
        end
        phases.include?("reception") ? phases + [ nil, "" ] : phases
      end

      # LA PORTE DE LA LISTE. Sans filtre design, elle ne bouge pas d'un iota :
      # la spine, active, hors gabarits. Avec un filtre design, c'est la porte du
      # DESIGN qui s'ouvre (`design_porte_for` : la spine, PLUS les chantiers
      # qu'un porteur du grant `conceptio` coordonne) — sinon un coordinateur
      # aurait rendu une liste vide là où son écran montre trente-sept chantiers.
      # #1170 (ISC-1076) — `?scope=hub` liste TOUT le hub, `member` (le DÉFAUT)
      # ne liste que la spine. Le défaut est le comportement d'avant, mot pour
      # mot : un client existant ne voit strictement rien changer, et l'ouverture
      # se demande. Une valeur inconnue est refusée, jamais ignorée — un filtre
      # qui se tait rend une liste qu'on lit de travers.
      PROJECT_SCOPES = %w[member hub].freeze

      def index_scope
        return Project.design_dropped_for(Current.user, Current.hub) if params[:design_dropped].to_s == "true"
        return Project.design_coordination_for(Current.user, Current.hub) if params[:design_phase].present?
        return Project.readable_in_hub(Current.user, Current.hub).active if requested_scope == "hub"

        accessible_projects.active.where(is_template: false)
      end

      def requested_scope
        valeur = params[:scope].presence&.to_s || "member"
        render_error("scope_unknown", :unprocessable_content, scope: valeur, known: PROJECT_SCOPES) unless PROJECT_SCOPES.include?(valeur)
        valeur
      end

      # 404 (et non 403) sur un projet d'un autre hub OU invisible : on ne confirme
      # jamais l'existence de ce qu'on n'a pas le droit de voir. La règle vient du
      # scope partagé `Project.accessible_to` (ISC-374) — elle était réécrite ici en
      # Ruby, ce qui la faisait diverger de celle de la spine et post-filtrait
      # l'index après pagination.
      def find_project = accessible_projects.find(params[:id])

      # #1159 × ISC-952 — LA LECTURE NE BOUGE PAS, L'ÉCRITURE S'ALIGNE SUR L'ÉCRAN.
      #
      # ISC-952 est tenu : `GET /projects` et `GET /projects/{id}` rendent
      # EXACTEMENT ce qu'ils rendaient — un grant de lentille n'élargit jamais la
      # spine (`find_project` ci-dessus, inchangé, et son banc dans
      # `conceptio_coordination_test`).
      #
      # Mais la PROCHAINE ÉTAPE est un geste de coordination depuis #1059 : elle
      # se note en réunion, sur un chantier dont on n'est pas membre. À l'écran,
      # c'est `Projects::DesignsController`, qui résout par
      # `design_coordination_for` ; ici c'est la même porte, pour que le même
      # geste aboutisse. Et il n'ouvre rien de plus : `ensure_design_fields_allowed!`
      # referme tout le reste en 403 explicite — pas en 200 silencieux.
      #
      # Le refus est bien un 403 et pas un 404, comme le veut la règle de refus du
      # design : la question « ce chantier existe-t-il pour toi ? » lui répond OUI
      # (il est listé dans sa lentille), et lui répondre 404 ensuite serait mentir
      # sur ce qu'il a sous les yeux.
      def find_writable_project
        accessible_projects.find_by(id: params[:id]) ||
          Project.design_coordination_for(Current.user, Current.hub).find(params[:id])
      end

      # L'outillage par défaut est celui de l'UI : le picker de création coche tous ses
      # outils. Un client peut restreindre (`tools[]=todoset&tools[]=vault`) ; sans le
      # paramètre, le projet naît équipé comme s'il avait été créé à la main.
      # #1025 — la liste est lue PAR HUB : un type que l'écran des outils vient
      # d'éteindre ne s'installe pas plus par l'API que par le picker. Fermer la
      # porte à l'écran seulement laisserait un agent la rouvrir.
      def install_tools(project)
        kinds =
          if params.key?(:tools)
            Array(params[:tools]).map(&:to_s) & Project.pickable_tools(Current.hub).keys
          else
            Project.default_tools(Current.hub)
          end
        kinds.each { |kind| project.install_tool!(kind: kind, creator: Current.user) }
        # Hors picker, comme à l'écran : un design naît avec sa « Conception ».
        project.conception_root(creator: Current.user) if project.design?
        # Parité interface ↔ API — et une FORMATION naît avec son outil
        # « Formation » (ISC-837/839), sans quoi elle n'a aucune porte vers ses
        # inscriptions : la même ligne que `ProjectsController#create`.
        project.participant_list_root(creator: Current.user) if project.academy?
      end

      # Les trois axes d'un design (phase, public visé, client/interne) se posent
      # à la création. Sans eux, un projet créé par la spine naissait en Réception
      # et sans axes : reprendre 13 designs d'un autre outil produisait 13 fiches
      # à recorriger une par une à l'écran. Les trois valeurs sont validées par le
      # modèle — une phase inconnue rend 422, elle ne se perd pas en silence.
      def project_params
        params.permit(:name, :description, :kind, :color, :time_tracking_enabled,
                      :design_phase, :design_project_type, :design_kind)
              .with_defaults(kind: "circle")
      end

      # `kind` est absent à dessein : changer la nature d'un projet après coup
      # déplacerait ses recordables sous une lentille qui ne les attend pas.
      # `design_phase` l'est depuis #1159 : elle se franchit par une transition,
      # elle ne se pose pas (refus explicite plus haut, jamais un silence).
      # Les trois champs du design (`ConceptionWriteAccess::MEMBER_FIELDS`)
      # sont ici : ils s'éditaient en place sur les écrans du triage et n'avaient
      # aucune porte API.
      #
      # Parité interface ↔ API — `access` (invite_only / all_access), `starts_on`
      # et `ends_on` s'écrivaient à l'écran et pas ici. Une date VIDÉE efface la
      # date (#806), exactement comme le formulaire : `""` devient `nil`.
      def update_params
        permitted = params.permit(:name, :description, :color, :status, :time_tracking_enabled, :featured, :pole_id,
                                  :design_project_type, :design_kind,
                                  :design_next_step, :design_received_on, :design_area_m2, :design_quote_euros,
                                  :access, :starts_on, :ends_on, :nova_watch, :folder_id)
        %i[starts_on ends_on].each { |cle| permitted[cle] = nil if permitted.key?(cle) && permitted[cle].blank? }
        permitted
      end
    end
  end
end
