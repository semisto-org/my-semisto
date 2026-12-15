module Api
  module V1
    # Polymorphic CRUD for ANY recordable type. Adding a recordable to the
    # registry below (and to Recording::RECORDABLE_TYPES) gives it an API the
    # same day — the completeness test fails otherwise.
    class RecordingsController < BaseController
      # ISC-225 — la spine Recording est hub-scopée (Projecto) : scope projecto requis.
      before_action -> { require_scope!(:projecto) }
      # Le Playbook (2026-10-24) a ses propres droits, lus sur les MÊMES
      # prédicats que l'écran (`RecordingsController#garde_du_playbook`).
      before_action :garde_du_playbook, except: %i[index create]

      # Chaque lien de visio crée une salle chez Google : au-delà de 10 en 10
      # minutes par personne, c'est une boucle, pas un geste.
      rate_limit to: 10, within: 10.minutes, only: :meeting_link, store: GoogleMeet::Cadence, name: "lien_visio",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests, message: I18n.t("meeting_link.erreur_cadence")) }

      # Chaque poussée renvoie les invitations à tous les invités : même cadence
      # que le lien de visio, même magasin.
      rate_limit to: 10, within: 10.minutes, only: :google_sync, store: GoogleMeet::Cadence, name: "google_sync",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests, message: I18n.t("meeting_link.erreur_cadence_google")) }

      # Annuler, rétablir et pousser vers Google préviennent des gens : jamais
      # au nom d'un membre qu'on regarde en prise d'identité.
      before_action :refuse_impersonation!, only: %i[cancel uncancel google_sync]
      # Une pièce jointe de notes qui n'est pas celle de la personne : refus nommé.
      rescue_from ApiDirectUpload::Refused do |e|
        render_error(e.code, :unprocessable_content, field: "notes")
      end

      # Une note vocale de commentaire : la borne de la Messagerie (`NOTE_MAX`).
      VOICE_NOTE_MAX = 25.megabytes

      BUILDERS = {
        "MessageBoard" => ->(_p) { MessageBoard.new },
        "Message" => ->(p) { Message.new(category: p[:category]) },
        "Comment" => ->(_p) { Comment.new },
        "Todoset" => ->(_p) { Todoset.new },
        "Todolist" => ->(_p) { Todolist.new },
        # #649 — le groupe est nu : son titre vit sur le Recording.
        "TodoGroup" => ->(_p) { TodoGroup.new },
        # #601 — une règle POSÉE à la création fait de la tâche une série ; sans
        # échéance il n'y a pas d'ancre, donc pas de récurrence.
        "Todo" => ->(p) {
          Todo.new(due_on: p[:due_on], recurrence_config: p[:recurrence_config] || {},
                   **TodoSeries.recurrence_attributes(recurrence: p[:recurrence], due_on: p[:due_on],
                                                      recurrence_until: p[:recurrence_until]))
        },
        "CardTable" => ->(_p) { CardTable.new },
        # ISC-121 — l'API pose une colonne DE TRAVAIL, jamais une colonne système.
        # Elle lisait le genre chez l'appelant : un jeton pouvait donc poser un
        # second « Triage » ou « Terminé », que la matrice de restrictions rendait
        # ensuite INDESTRUCTIBLE (ni renommable, ni archivable, ni supprimable) —
        # aucun geste d'écran ne permettait de le retirer. Les colonnes système
        # naissent avec le tableau (`Project#add_tool`) et n'ont pas à être posées
        # à la main ; le genre n'est donc plus un paramètre. Garde de fond
        # (unicité par tableau) sur la spine : `Recording#card_column_matrix_locks`.
        "CardColumn" => ->(_p) { CardColumn.new(kind: "normal") },
        "Card" => ->(p) { Card.new(due_on: p[:due_on]) },
        "Vault" => ->(_p) { Vault.new },
        "Document" => ->(_p) { Document.new },
        "Upload" => ->(p) { Upload.new(caption: p[:caption]) },
        "CloudLink" => ->(p) { CloudLink.new(url: p[:url], service: p[:service], notes: p[:notes].nil? ? nil : CorpsRicheAvecPieces.resoudre(p[:notes].to_s, user: Current.user, hub: Current.hub)) },
        "Schedule" => ->(_p) { Schedule.new },
        # ISC-1261 (#1255) — `meeting_mode` s'écrit dès la création. La clé
        # ABSENTE laisse le défaut de la colonne (`true`) : un import ou un
        # agent qui ne la connaît pas compose toujours une réunion.
        "ScheduleEntry" => ->(p) {
          ScheduleEntry.new(starts_at: p[:starts_at], ends_at: p[:ends_at], all_day: p[:all_day], location: p[:location],
                            meeting_mode: p.key?(:meeting_mode) ? (ActiveModel::Type::Boolean.new.cast(p[:meeting_mode]) || false) : true)
        },
        # Phase 6b.2 — retour de séance : rating + commentaire + recommandation, relié à une séance.
        "SessionFeedback" => ->(p) { SessionFeedback.new(schedule_entry_id: p[:schedule_entry_id], contact_id: p[:contact_id], rating: p[:rating], comment: p[:comment].to_s, would_recommend: p[:would_recommend]) },
        "Questionnaire" => ->(_p) { Questionnaire.new },
        # 2026-10-27 — l'outil « Rétrospective ». Une rétro naît par
        # `Retrospective.start!` (cf. `create`) ; un post-it sous sa rétro.
        "RetrospectiveBoard" => ->(_p) { RetrospectiveBoard.new },
        "Retrospective" => ->(p) { Retrospective.new(kind: p[:kind].presence || "end_of_project", held_on: p[:held_on]) },
        "RetroNote" => ->(p) { RetroNote.new(kind: p[:kind]) },
        "Question" => ->(p) { Question.new(frequency: p[:frequency] || "weekly") },
        "Answer" => ->(_p) { Answer.new },
        "Campfire" => ->(_p) { Campfire.new },
        "Inbox" => ->(_p) { Inbox.new },
        "InboxForward" => ->(p) { InboxForward.new(from_email: p[:from_email], subject: p[:subject]) },
        "ParticipantList" => ->(_p) { ParticipantList.new },
        "ParticipantCategory" => ->(p) { ParticipantCategory.new(label: p[:label], price_cents: p[:price_cents], quota: p[:quota]) },
        # Phase 6b.2 — pack d'inscription : lot de tarifs vendu à prix groupé (les items
        # pack↔tarif se posent ensuite, via la surface Academio).
        "TrainingPack" => ->(p) { TrainingPack.new(name: p[:name], price_cents: p[:price_cents] || 0) },
        "Participant" => ->(p) { Participant.new(contact_id: p[:contact_id], participant_category_id: p[:participant_category_id], status: p[:status] || "registered", source: p[:source] || "manual") },
        # ISC-244.1/266 — document de formation. La pièce jointe (`file`) se dépose
        # via le portail My Semisto (upload multipart) ; la création par la spine reste
        # minimale (métadonnées). `uploaded_at` défaut = maintenant.
        "TrainingDocument" => ->(p) { TrainingDocument.new(name: p[:name], schedule_entry_id: p[:schedule_entry_id], uploaded_by: p[:uploaded_by] || "team", uploaded_at: p[:uploaded_at] || Time.current) },
        "Palette" => ->(_p) { Palette.new },
        "PaletteItem" => ->(p) { PaletteItem.new(name: p[:name], common_name: p[:common_name], strata: p[:strata], quantity: p[:quantity] || 1, unit_price_cents: p[:unit_price_cents] || 0, external_variety_id: p[:external_variety_id], status: p[:status] || "proposed", target_density: p[:target_density], supplier: p[:supplier], conditioning: p[:conditioning], lead_time: p[:lead_time], planting_period: p[:planting_period], soil_preparation: p[:soil_preparation], protection: p[:protection], pruning: p[:pruning], first_year_watering: p[:first_year_watering], recurring_care: p[:recurring_care], productivity: p[:productivity], notes: p[:notes]) },
        # D15 — la scène Concept absorbe le Plan ; patches/composition/éléments
        # WASPA suivent la spine (gardes patch_item_* sur Recording).
        "Concept" => ->(p) { Concept.new(width_m: p[:width_m], height_m: p[:height_m], calibration: p[:calibration] || {}) },
        "Patch" => ->(p) { Patch.new(name: p[:name], color: p[:color] || "#5b5781", state: p[:state] || "sketch", vertices: p[:vertices] || []) },
        "PatchItem" => ->(p) { PatchItem.new(palette_item_id: p[:palette_item_id], quantity: p[:quantity] || 0) },
        "CanvasFeature" => ->(p) { CanvasFeature.new(kind: p[:kind], name: p[:name] || "", geometry: p[:geometry] || {}) },
        # ISC-602 — le calque de croquis : traits vectoriels normalisés, la
        # règle de forme (couleurs, pression, bornes) vit au modèle.
        "SketchLayer" => ->(p) { SketchLayer.new(name: p[:name] || I18n.t("conceptio.editor.sketch.default_name", date: I18n.l(Date.current)), strokes: p[:strokes] || []) },
        "PlantMarker" => ->(p) { PlantMarker.new(x: p[:x], y: p[:y], number: p[:number], species_name: p[:species_name], diameter_cm: p[:diameter_cm], palette_item_id: p[:palette_item_id]) },
        # ISC-931 (#1051) — le rattachement d'une photo de chantier à ce qu'elle
        # montre. Deux champs, et les deux viennent du client : l'identifiant
        # IMMICH de la photo (Terranova ne garde aucune ligne par média) et le
        # `Recording` du sujet. Les trois refus — sujet non rattachable, sujet
        # d'un autre projet, photo déjà rattachée — sont sur la SPINE : cette
        # porte-ci compose exactement comme l'écran, et se fait refuser pareil.
        "WorksitePhotoLink" => ->(p) { WorksitePhotoLink.new(asset_id: p[:asset_id], subject_recording_id: p[:subject_recording_id]) },
        # T5 (D2) — la dénormalisation `projects.design_phase` suit sur la spine,
        # par construction ; les gabarits de phase restent un geste web.
        "PhaseTransition" => ->(p) { PhaseTransition.new(from_phase: p[:from_phase], to_phase: p[:to_phase], note: p[:note]) },
        "Annotation" => ->(p) { Annotation.new(body: p[:body], x: p[:x], y: p[:y], resolved: p[:resolved] || false) },
        # T7c (D9) — la prise de vue passe par le geste web (capture du canvas) ;
        # l'API peut poser une version nue (note/kind) mais ne capture pas.
        "DesignVersion" => ->(p) { DesignVersion.new(kind: p[:kind] || "named", note: p[:note], snapshot: p[:snapshot] || {}, metrics: p[:metrics] || {}) },
        # ISC-1392 (#1326) — la carte publique par la spine. Les gardes
        # (« une active par design », « une version NOMMÉE seulement », « la
        # version appartient à CE design ») vivent au modèle : cette porte-ci se
        # fait refuser exactement comme l'écran.
        #
        # `design_project_id` vient du `project_id` DE L'APPELANT — celui que
        # `create` a résolu dans `openable_projects` — et surtout PAS du projet
        # de la version demandée. Le déduire de la version ferait publier le plan
        # d'un AUTRE hub sous un slug qu'on choisit : la version n'est pas
        # autorisée ici, le projet l'est. Le modèle exige ensuite que les deux
        # coïncident, et la spine le revérifie (`publication_under_concept`).
        #
        # Le slug est facultatif — sans lui, il se dérive du nom du projet.
        "PlanPublication" => ->(p) {
          projet = Project.find_by(id: p[:project_id])
          version = Recording.where(bucket_id: p[:project_id], recordable_type: "DesignVersion")
                             .find_by(id: p[:design_version_id])
          PlanPublication.new(design_version_id: version&.recordable_id, design_project_id: p[:project_id],
                              slug: p[:slug].presence || PlanPublication.slug_for(projet&.name),
                              settings: p[:settings] || {}, published_at: Time.current)
        },
        # 7b.4-V1.x T1 — l'amont (ISC-512→516). L'analyse et l'entrevue sont des
        # singletons par projet (garde sur la spine) ; la méthodologie n'accepte
        # que les `node_key` de la trame `DesignMethodology`.
        "SiteAnalysis" => ->(p) { SiteAnalysis.new(sections: p[:sections] || {}, water_access: p[:water_access]) },
        "MethodologyItem" => ->(p) { MethodologyItem.new(node_key: p[:node_key], status: p[:status] || "todo", notes: p[:notes]) },
        "Interview" => ->(p) { Interview.new(responses: p[:responses] || {}, notes: p[:notes]) },
        "ObservationNote" => ->(p) { ObservationNote.new(body: p[:body], captured_at: p[:captured_at], latitude: p[:latitude], longitude: p[:longitude]) },
        "SoilSample" => ->(p) { SoilSample.new(depth_cm: p[:depth_cm], lab_status: p[:lab_status] || "pending", location_label: p[:location_label], pollutant_flag: p[:pollutant_flag] || false, results: p[:results] || {}) },
        # T3 (D7) — le devis et ses lignes. Les totaux ne se posent JAMAIS par
        # l'API : ils se calculent des lignes (ou du repli legacy).
        #
        # #1160 — LE STATUT NON PLUS. Il se lisait chez l'appelant : un jeton
        # posait donc `sent` ou `accepted` sans événement d'activité, sans
        # courriel au porteur, sans `accepted_via` et sans recette Administratio
        # — l'inverse de la parité, l'API contournant ce que l'écran garantit.
        # Un devis naît en brouillon ; il en sort par ses trois gestes
        # (`quote_send`, `quote_accept`, `quote_new_version`).
        "Quote" => ->(p) { Quote.new(version: p[:version] || 1, status: "draft", vat_rate: p[:vat_rate] || "21", valid_until: p[:valid_until], client_comment: p[:client_comment]) },
        "QuoteLine" => ->(p) { QuoteLine.new(description: p[:description], quantity: p[:quantity] || 1, unit: p[:unit], unit_price_cents: p[:unit_price_cents] || 0, position: p[:position] || 0) },
        # T9 (ISC-533) — le suivi de vie : ce qui pousse vraiment, ce qu'on y a
        # fait, ce qu'on a observé en revenant.
        "PlantRecord" => ->(p) { PlantRecord.new(status: p[:status] || "alive", health_score: p[:health_score] || 100, notes: p[:notes], plant_marker_id: p[:plant_marker_id], palette_item_id: p[:palette_item_id]) },
        "Intervention" => ->(p) { Intervention.new(happened_on: p[:happened_on], kind: p[:kind], notes: p[:notes], plant_record_id: p[:plant_record_id]) },
        "FollowUpVisit" => ->(p) { FollowUpVisit.new(happened_on: p[:happened_on], kind: p[:kind], notes: p[:notes]) },
        # #1242 — `beyond_package` s'écrit TEL QUEL, sans correction silencieuse :
        # posé sans `billable`, il repart en 422 avec sa phrase (invariant du
        # modèle). Un client qui se contredit l'apprend ; l'écran, lui, ne lit la
        # case que sous « Facturable » et ne peut donc pas se contredire.
        "Timesheet" => ->(p) { Timesheet.new(user_id: p[:user_id], worked_on: p[:worked_on], hours: p[:hours], billable: p[:billable], beyond_package: p[:beyond_package] || false, description: p[:description], phase: p[:phase]) },
        # ISC-35 — Contact is a recordable whose Recording always lives in the hub's HQ
        # project (created by Contact's own callback). Handled specially in #create
        # (see create_contact) rather than composed in an arbitrary project_id.
        "Contact" => ->(p) { Contact.new(kind: p[:kind] || "person") },
        # ISC-141 — positions maps "<todolist_recording_id>" => 0..100.
        "HillChartSnapshot" => ->(p) { HillChartSnapshot.new(positions: p[:positions] || {}) },
        # ISC-1137 (#1181) — une demande du Terranova Builder. Le STATUT ne se
        # pose pas (elle naît « Nouveau » et n'en sort que par les transitions de
        # B4) ; le contexte de capture, lui, s'accepte À LA CRÉATION SEULEMENT —
        # `attr_readonly` au modèle, parce qu'un constat qu'on peut retoucher
        # n'est plus un constat. Le bucket est TOUJOURS le projet builder :
        # un `project_id` fourni est ignoré (cf. `create`).
        # 2026-10-24 — le Playbook. Le bucket est TOUJOURS le QG du hub (cf.
        # `create`) ; une page vit sous son chapitre (`parent_id`) et naît en
        # brouillon sauf statut donné.
        "PlaybookChapter" => ->(p) { PlaybookChapter.new(position: p[:position] || 0) },
        "PlaybookPage" => ->(p) {
          PlaybookPage.new(position: p[:position] || 0, status: p[:status].presence || "draft",
                           key_page: ActiveModel::Type::Boolean.new.cast(p[:key_page]) || false, review_on: p[:review_on])
        },
        "BuilderRequest" => ->(p) {
          BuilderRequest.new(kind: p[:kind], page_url: p[:page_url], route: p[:route],
                             screen: p[:screen], interface: p[:interface],
                             origin_hub_id: p[:origin_hub_id], user_agent: p[:user_agent],
                             viewport: p[:viewport])
        }
      }.freeze

      # #1160 — les champs qu'un devis ne se laisse PAS poser : chacun est le
      # résidu d'un geste (envoyer, accepter), pas une donnée qu'on saisit.
      QUOTE_LIFECYCLE_FIELDS = %w[status sent_on accepted_on accepted_via].freeze

      def index
        scope = visible_recordings.active
        scope = scope.where(recordable_type: params[:type]) if params[:type].present?
        scope = scope.where(bucket_id: params[:project_id]) if params[:project_id].present?
        # Une page du Playbook non publiée ne se liste qu'aux admins du hub.
        unless Playbook.gestionnaire?(Current.user, current_hub)
          scope = scope.where.not(recordable_type: "PlaybookPage",
                                  recordable_id: PlaybookPage.where.not(status: "published").select(:id))
        end

        if params[:assigned_to].present?
          # `assigned_to` ne s'applique qu'aux tâches (jointure `todo_assignments`).
          # Combiné à un `type` non-Todo, la requête se contredit : on refuse en 422
          # plutôt que de renvoyer une liste vide qui passerait pour « rien à faire ».
          if params[:type].present? && params[:type] != "Todo"
            return render_error("assigned_to_todo_only", :unprocessable_content, type: params[:type])
          end
          scope = scope.where(recordable_type: "Todo", recordable_id: assigned_todo_ids)
            .includes(recordable: :assignees)
        end

        # `offset` — la page fait 100 au plus ; sans lui, un projet de 101
        # documents rendait le 101ᵉ invisible à toute sonde (découvert par la
        # sonde ISC-585 sur « Base de connaissances (archive) », pile 100).
        render json: RecordingResource.new(
          scope.order(created_at: :desc).offset(params[:offset].to_i).limit(100)
        ).serialize
      end

      def show
        render json: RecordingResource.new(find_recording, params: { detail: true }).serialize
      end

      def create
        type = params.require(:type)
        builder = BUILDERS[type] or return render_error("unknown_type", :unprocessable_content, type: type)
        return create_contact if type == "Contact"
        # #1160 — jamais un 200 sur une écriture ignorée : un client qui demande
        # `status=sent` à la création doit l'apprendre, pas recevoir un brouillon
        # en croyant avoir envoyé.
        if type == "Quote" && params[:status].present? && params[:status] != "draft"
          return render_error("use_quote_transitions", :unprocessable_content, field: "status")
        end

        # Un fichier arrive en multipart, comme à l'écran (`UploadsController#create`).
        # Sans lui, l'API composait un Upload SANS fichier : une fiche qui promet un
        # document et n'en a aucun — invisible au gate de complétude, qui compte les
        # routes et pas ce qu'elles produisent. Le titre reprend le nom du fichier
        # quand l'appelant n'en donne pas, même défaut qu'à l'écran.
        file = params[:file] if type == "Upload"
        return render_error("file_required", :unprocessable_content, type: type) if type == "Upload" && file.blank?

        # ISC-1137 — une demande du Builder ne CHOISIT pas son bucket : il n'y en
        # a qu'un, le projet singleton, et il vit dans un hub dont l'appelant
        # n'est pas membre. Demander un `project_id` ici n'aurait aucun sens ; en
        # accepter un en aurait un mauvais.
        #
        # #1170 (ISC-1072/1076) — partout ailleurs on RÉSOUT large, et on REFUSE
        # au modèle. Un porteur de jeton qui vient de lire le projet en 200
        # (`writable: false`) et qui tente d'y écrire doit s'entendre dire 403
        # `read_only_project`, pas 404 « ça n'existe pas » : la question « ce
        # projet existe-t-il pour toi ? » lui répond OUI depuis le 2026-09-09. Le
        # refus vient de `ProjectWriteGuarded`, jamais d'une garde recopiée ici.
        project = if type == "BuilderRequest"
          Project.builder
        elsif type.start_with?("Playbook")
          Playbook.bucket_for(current_hub) or return render_error("not_found", :not_found)
        else
          openable_projects.find(params.require(:project_id))
        end
        # #1170 — LE PARENT VIT DANS LE PROJET CIBLE, ET ON LE DIT.
        #
        # Cette cohérence-là était tenue PAR ACCIDENT : `parent_recording` était
        # borné à `visible_recordings`, si bien qu'un parent d'un projet
        # `invite_only` sortait du scope et rendait 404 — jamais parce que la
        # spine l'aurait refusé. En élargissant la RÉSOLUTION (ISC-1071), le
        # hasard tombe : composer dans un projet ouvert sous un parent d'un autre
        # projet passerait, et produirait un élément dont le fil d'Ariane ment.
        # Le refus est donc explicite et nommé, jamais un 404 de circonstance.
        parent = parent_recording
        if parent && parent.bucket_id != project.id
          return render_error("parent_not_in_project", :unprocessable_content,
                              parent_id: parent.id, project_id: project.id)
        end
        if type.start_with?("Playbook") && !playbook_creation_permise?(type, parent)
          return render_error("forbidden", :forbidden, type: type)
        end
        # 2026-10-27 — l'outil « Rétrospective », par les MÊMES portes que l'écran :
        # une rétro naît sous la racine de l'outil, fiche projet préremplie ; une
        # tâche posée SOUS une rétro est une action décidée (étape 4), rangée dans
        # la liste d'actions de la rétro, trois au plus.
        if type == "Retrospective"
          unless parent&.recordable_type == "RetrospectiveBoard"
            return render_error("invalid_parent", :unprocessable_content, expected: "RetrospectiveBoard")
          end
          recording = Retrospective.start!(parent, creator: Current.user, title: params[:title], kind: params[:kind],
                                                   held_on: params[:held_on], facilitator_id: params[:facilitator_id])
          return render json: RecordingResource.new(recording).serialize, status: :created
        end
        if type == "RetroNote"
          return render_error("invalid_parent", :unprocessable_content, expected: "Retrospective") unless parent&.recordable_type == "Retrospective"

          # Le texte d'un post-it, nettoyé comme à l'écran (`Retrospective#add_note!`) ;
          # vide, il n'y a pas de post-it.
          params[:title] = params[:title].to_s.squish
          return render_error("title_required", :unprocessable_content, type: type) if params[:title].empty?
        end
        if type == "Todo" && parent&.recordable_type == "Retrospective"
          retro = parent.recordable
          return render_error("retro_actions_full", :unprocessable_content, max: Retrospective::MAX_ACTIONS) if retro.actions_full?

          # La même borne que l'assignation d'une tâche (`assign`) : qui ne peut
          # pas voir le projet ne reçoit pas d'action (ni sa notification).
          intrus = retro.foreign_assignee_ids(params[:assignee_ids])
          return render_error("not_project_members", :unprocessable_content, user_ids: intrus) if intrus.any?

          begin
            recording = retro.add_action!(title: params[:title], due_on: params[:due_on], assignee_ids: params[:assignee_ids],
                                          creator: Current.user)
          rescue Retrospective::ActionsFull
            return render_error("retro_actions_full", :unprocessable_content, max: Retrospective::MAX_ACTIONS)
          end
          recording.subscribe!(Current.user)
          return render json: RecordingResource.new(recording).serialize, status: :created
        end
        recordable = builder.call(params)
        # Attaché AVANT de composer : `Recording.compose!` valide le recordable neuf,
        # donc la borne de taille du modèle (`Upload#file_within_size_limit`, plus
        # haute dans un Document que dans un coffre) s'applique ici sans être
        # recopiée — et un fichier refusé ne laisse pas derrière lui une fiche vide.
        recordable.file.attach(file) if file
        recording = Recording.compose!(
          bucket: project, creator: Current.user, parent: parent,
          recordable: recordable, title: params[:title].presence || uploaded_filename(file)
        )
        if params[:body] && recording.recordable.respond_to?(:body)
          corps = recording.recordable.is_a?(PlaybookPage) ? PlaybookPage.avec_envois(params[:body]) : params[:body]
          recording.recordable.update!(body: corps)
        end
        # #600 — « Quand c'est fait » se pose dès la création par la spine, comme
        # à l'écran. Le bornage aux membres du projet vit sur le modèle.
        if params.key?(:completion_watcher_ids) && recording.recordable.is_a?(Todo)
          recording.recordable.completion_watcher_ids = Array(params[:completion_watcher_ids])
        end
        # #601 — la première occurrence naît avec la série, par la spine comme
        # par l'écran : le même entonnoir (`TodoSeries`), pas une seconde règle.
        TodoSeries.new(recording.recordable).seed! if recording.recordable.is_a?(Todo) && recording.recordable.series?
        recording.recordable.add_author!(Current.user) if recording.recordable.is_a?(PlaybookPage)
        recording.subscribe!(Current.user)
        recording.record_event!(actor: Current.user, action: "created")

        render json: RecordingResource.new(recording).serialize, status: :created
      end

      # PATCH — cycle de vie complet des recordings par l'API : titre, corps, échéance,
      # et complétion des tâches (#345). La complétion passe par la mécanique du modèle
      # (`Todo#complete!`), jamais par une écriture directe du booléen : c'est elle qui
      # pose l'événement d'activité et l'auteur de la complétion.
      def update
        recording = find_recording
        recordable = recording.recordable

        # Garde AVANT toute mutation : `completed` n'a de sens que pour une tâche.
        if params.key?(:completed) && !recordable.is_a?(Todo)
          return render_error("completed_todo_only", :unprocessable_content, type: recording.recordable_type)
        end
        # #793 — la garde d'édition d'un message vaut ICI aussi. L'API lit le
        # MÊME prédicat que l'écran (`Message#editable_by?`) : une règle qui ne
        # tiendrait que côté web serait une règle contournable par un token.
        if recordable.is_a?(Message) && !recordable.editable_by?(Current.user)
          return render_error("not_editable", :forbidden, type: recording.recordable_type)
        end
        # ISC-1133 — la même garde, lue au MÊME endroit que l'écran
        # (`BuilderRequest#editable_by?`) : l'auteur tant que c'est « Nouveau »,
        # un bâtisseur toujours. Une règle qui ne tiendrait que côté web serait
        # une règle contournable par un jeton.
        if recordable.is_a?(BuilderRequest) && !recordable.editable_by?(Current.user)
          return render_error("not_editable", :forbidden, type: recording.recordable_type)
        end
        # #739 — parité interface ↔ API (2026-10-05) : on ne corrige que SON
        # commentaire, lu sur le MÊME prédicat que l'écran. Le PATCH polymorphe
        # laissait n'importe quel lecteur du fil réécrire celui d'un autre.
        if recordable.is_a?(Comment) && !recordable.editable_by?(Current.user)
          return render_error("not_editable", :forbidden, type: recording.recordable_type)
        end
        # Un commentaire corrigé ne devient pas vide : sans texte ni fichier joint, il
        # n'y a plus rien à lire (le geste voulu est la corbeille).
        if recordable.is_a?(Comment) && params.key?(:body) &&
           Nokogiri::HTML5.fragment(params[:body].to_s).text.strip.empty? && !params[:body].to_s.include?(ActionText::Attachment.tag_name)
          return render_error("body_required", :unprocessable_content)
        end
        # #157 — le texte d'un post-it de rétro est à son auteur : les autres le
        # votent (`voted`), ils ne le réécrivent pas. Seul le texte est gardé.
        if recordable.is_a?(RetroNote) && params.key?(:title) && !recordable.editable_by?(Current.user)
          return render_error("not_editable", :forbidden, type: recording.recordable_type)
        end
        # ISC-1152/1154 (#1183) — LES NOTES INTERNES NE S'ÉCRIVENT QU'AVEC LE
        # GRANT. La garde d'édition ci-dessus ne suffit pas : l'AUTEUR d'une
        # demande « Nouveau » la passe, et il n'est pas bâtisseur pour autant —
        # il pourrait donc écrire dans la zone qu'on lui cache en lecture. Le
        # refus est ici, explicite, et il nomme le scope manquant.
        if params.key?(:builder_notes) &&
           !(recordable.is_a?(BuilderRequest) && current_api_token.scope?(:builder, Current.hub))
          return render_error("insufficient_scope", :forbidden, required: "builder")
        end
        # #1160 — LE CYCLE DE VIE D'UN DEVIS PASSE PAR SES GESTES, jamais par un
        # champ. Le PATCH ignorait ces quatre clés en silence et rendait 200 : le
        # client croyait avoir daté un envoi ou enregistré une acceptation.
        if recordable.is_a?(Quote) && (champs = QUOTE_LIFECYCLE_FIELDS & params.keys).any?
          return render_error("use_quote_transitions", :unprocessable_content, fields: champs)
        end

        # ISC-1045 (#1161) — UNE SEULE PORTE pour l'annulation. Poser
        # `cancelled_at` en attribut brut contournerait les refus du modèle, la
        # trace d'activité et les notifications : le refus est explicite et
        # NOMME la porte à emprunter plutôt que d'ignorer le champ en silence.
        if params.key?(:cancelled_at) || params.key?(:cancellation_reason)
          return render_error("use_cancel", :unprocessable_content,
                              reason: "POST/DELETE /recordings/{id}/cancel")
        end

        # Le Playbook — une page se modifie par son geste (`PlaybookPage#revise!`) :
        # la version d'avant est gardée, et qui modifie devient auteur.
        if recordable.is_a?(PlaybookPage)
          if params[:status].present? && !PlaybookPage::STATUSES.include?(params[:status])
            return render_error("invalid", :unprocessable_content, field: "status")
          end
          reglages = {}
          reglages[:status] = params[:status] if params[:status].present?
          reglages[:key_page] = ActiveModel::Type::Boolean.new.cast(params[:key_page]) if params.key?(:key_page)
          reglages[:review_on] = params[:review_on].presence if params.key?(:review_on)
          recordable.revise!(author: Current.user, title: params[:title], body: params[:body], **reglages)
          return render json: RecordingResource.new(recording.reload).serialize
        end

        touched = begin
          update_fields(recording, recordable)
        rescue ScheduleEntry::NotOrganizerError
          # ISC-1261 (#1255) — la bascule du mode réunion est un geste
          # d'organisateur : le même 403 que l'écran, quelle que soit la porte.
          return render_error("organizers_only", :forbidden)
        rescue ScheduleEntry::MeetingRunning
          return render_error("meeting_running", :unprocessable_content)
        rescue ScheduleEntry::NotAMeeting
          return render_error("not_a_meeting", :unprocessable_content)
        rescue ScheduleEntry::UnknownMeetingType => e
          return render_error("unknown_meeting_type", :unprocessable_content, reason: e.message)
        rescue ApiDirectUpload::Refused => e
          # Un fichier joint à un commentaire qui n'est pas celui de cette personne.
          return render_error(e.code, :unprocessable_content, field: "body")
        end
        recording.record_event!(actor: Current.user, action: "updated") if touched
        apply_completion(recording, recordable) if params.key?(:completed)

        render json: RecordingResource.new(recording.reload).serialize
      end

      def destroy
        recording = find_recording
        # La même garde que l'écran (`recordings#trash`), lue sur le même
        # prédicat : une règle qui ne tiendrait que côté web serait une règle
        # contournable par un jeton.
        # Parité interface ↔ API (2026-10-05) — le COMMENTAIRE porte le même
        # prédicat (#782) : on ne jette que le sien.
        if (recording.recordable.is_a?(Timesheet) || recording.recordable.is_a?(Comment)) &&
           !recording.recordable.trashable_by?(Current.user)
          return render_error("not_trashable", :forbidden, type: recording.recordable_type)
        end

        recording.trash!
        head :no_content
      end

      # ── Les GESTES de la spine (ISC-440) ───────────────────────────────────
      #
      # Chacun APPELLE la méthode du modèle, jamais une écriture directe : c'est
      # elle qui pose l'événement d'activité, les notifications et les @mentions.
      # Une API qui écrirait la table à la main produirait des données correctes
      # et un fil d'activité muet.

      def comments
        recording = find_recording
        body = params[:body].to_s
        # Une note vocale (`voice_note` : le `signed_id` d'un envoi direct réservé par
        # CETTE personne pour CE hub, comme la Messagerie) peut tenir lieu de texte,
        # comme le fil v1 (`CommentsController#create`). Sa borne est celle de la
        # Messagerie ; son type est gardé par le modèle (`HasVoiceNote`).
        note = params[:voice_note].presence && ApiDirectUpload.blob_for!(params[:voice_note], user: Current.user, hub: Current.hub)
        raise ApiDirectUpload::Refused, "voice_note_too_large" if note && note.byte_size > VOICE_NOTE_MAX
        # Le type se vérifie AVANT de poster : on ne crée pas un commentaire pour l'annuler.
        if note && !(note.content_type.to_s.start_with?("audio/") || HasVoiceNote::ACCEPTED_AUDIO_TYPES.include?(note.content_type.to_s))
          return render_error("invalid", :unprocessable_content, messages: [ I18n.t("errors.voice_note.invalid_type") ])
        end
        return render_error("body_required", :unprocessable_content) if body.blank? && note.nil?

        # Parité interface ↔ API (2026-10-05) — le MÊME geste que l'écran
        # (`CommentPosting`) : les @mentions se résolvent dans la pièce du
        # projet, et `kind: "reply"` part par courriel sous un forward. Avant,
        # un « @Marie » posté par jeton ne prévenait personne.
        # Tout ou rien : une note refusée (ce n'est pas un son) ne laisse pas un
        # commentaire à moitié posé.
        comment = ApplicationRecord.transaction do
          posted = CommentPosting.post!(recording, creator: Current.user, body: body, hub: Current.hub, kind: params[:kind])
          posted.recordable.update!(voice_note: note) if note
          posted
        end
        render json: RecordingResource.new(comment).serialize, status: :created
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content, field: "voice_note")
      end

      def boost
        recording = find_recording
        recording.boost!(booster: Current.user, content: params[:content].presence || "🙌")
        render json: RecordingResource.new(recording.reload).serialize, status: :created
      end

      def unboost
        recording = find_recording
        # On ne retire QUE le sien : un jeton ne défait pas le boost d'un autre.
        # `boost_id` (facultatif) nomme LEQUEL des siens, comme la Messagerie ;
        # sans lui, le premier, comme avant.
        mes_boosts = recording.boosts.where(booster: Current.user)
        boost = params[:boost_id].present? ? mes_boosts.find_by(id: params[:boost_id]) : mes_boosts.order(:created_at).first
        return render_error("boost_not_found", :not_found) unless boost

        boost.destroy!
        head :no_content
      end

      # Sans `user_id`, sa propre souscription. Avec, « Ajouter/retirer des
      # personnes… » du bloc d'abonnés (v1 `SubscriptionsController#create`,
      # #740) : la personne visée doit pouvoir VOIR le recording
      # (`mentionable_users` de son projet), sinon 403 `not_subscribable`. Le
      # geste écrit sur le projet : un lecteur reçoit `read_only_project`.
      def subscribe
        recording = find_recording
        cible = subscription_target(recording)
        return render_error("not_subscribable", :forbidden) unless cible

        recording.subscribe!(cible)
        head :no_content
      end

      def unsubscribe
        recording = find_recording
        cible = subscription_target(recording)
        return render_error("not_subscribable", :forbidden) unless cible
        return render_error("always_notified", :forbidden) if recording.always_notified?(cible)

        recording.subscriptions.where(user: cible).destroy_all
        head :no_content
      end

      # ISC-405 (solde) — le marque-page, hérité par tout recordable. POST pose,
      # DELETE retire — idempotents tous les deux (pas un toggle aveugle par
      # l'API : un script rejoué ne doit pas défaire ce qu'il vient de poser).
      def bookmark
        recording = find_recording
        recording.bookmarks.find_or_create_by!(user: Current.user)
        render json: { bookmarked: true, id: recording.id }, status: :created
      end

      def unbookmark
        recording = find_recording
        recording.bookmarks.where(user: Current.user).destroy_all
        render json: { bookmarked: false, id: recording.id }
      end

      # ── #1062 (ISC-963) — MIS EN AVANT, par l'API ───────────────────────────
      #
      # Motif exact de `bookmark` / `unbookmark`. Le plafond de dix et la règle
      # « membres du projet » ne sont PAS réécrits ici : ils vivent sur le
      # modèle, et cette porte-ci les rencontre comme l'écran. C'est tout
      # l'intérêt de les y avoir posés — un `POST` forgé bute au même endroit
      # qu'un clic.
      def spotlight
        recording = find_recording
        unless recording.spotlightable_by?(Current.user)
          return render_error("spotlight_members_only", :forbidden, id: recording.id)
        end

        recording.spotlight!(by: Current.user)
        render json: { spotlighted: true, id: recording.id, spotlighted_at: recording.spotlighted_at },
               status: :created
      rescue ActiveRecord::RecordInvalid
        render_error("spotlight_cap", :unprocessable_content, cap: Recording::SPOTLIGHT_CAP)
      end

      def unspotlight
        recording = find_recording
        unless recording.spotlight_manageable_by?(Current.user)
          return render_error("spotlight_members_only", :forbidden, id: recording.id)
        end

        recording.unspotlight!(by: Current.user)
        render json: { spotlighted: false, id: recording.id }
      end

      def read
        find_recording.mark_read!(Current.user)
        head :no_content
      end

      # Assigner : une tâche ou une carte, mêmes deux tables d'assignation, même
      # geste. On REMPLACE la liste (PATCH), on ne l'ajoute pas — c'est ce que
      # fait déjà l'interface, et c'est ce qui rend le geste idempotent.
      def assignees
        recording = find_recording
        recordable = recording.recordable
        unless recordable.respond_to?(:assignee_ids)
          return render_error("assignable_only", :unprocessable_content, type: recording.recordable_type)
        end

        demandes = Array(params[:assignee_ids]).map(&:to_i).uniq
        # Bornage à qui PEUT VOIR le projet (`Project#assignable_users`) :
        # assigner quelqu'un qui n'y a pas accès lui poserait une tâche invisible
        # dans « Mes tâches ». Sur un projet `invite_only`, ce sont ses membres ;
        # sur un projet ouvert à tout le hub, tout le hub (Michael, 2026-10-31).
        # L'interface n'offre que ces personnes ; l'API doit refuser les autres
        # explicitement, sinon la règle ne tient que par l'écran.
        membres = recording.bucket.assignable_users.pluck(:id)
        intrus = demandes - membres
        if intrus.any?
          return render_error("not_project_members", :unprocessable_content, user_ids: intrus)
        end

        recordable.assignee_ids = demandes
        recording.record_event!(actor: Current.user, action: "updated")
        render json: RecordingResource.new(recording.reload).serialize
      end

      # Déplacer une carte vers une autre colonne. Le geste vit sur le modèle
      # (`Card#move_to!`) : entrer dans « Terminé » horodate la complétion, en
      # sortir l'efface, la mise en attente est un état, et le déplacement laisse
      # une trace datée au fil. L'API n'en réimplémente aucune.
      def column
        recording = find_recording
        unless recording.recordable.is_a?(Card)
          return render_error("card_only", :unprocessable_content, type: recording.recordable_type)
        end

        cible = openable_recordings.find(params.require(:card_column_id))
        unless cible.recordable.is_a?(CardColumn) && cible.parent_id == recording.parent&.parent_id
          return render_error("column_of_same_table_required", :unprocessable_content)
        end

        recording.recordable.move_to!(cible, actor: Current.user,
                                      on_hold: ActiveModel::Type::Boolean.new.cast(params[:on_hold]) || false,
                                      position: params[:position])
        render json: RecordingResource.new(recording.reload).serialize
      end

      # Déplacer vers un autre projet. Le geste vit sur la spine
      # (`Recording#move_to_project!`) : atterrissage dans le MÊME outil du projet
      # cible (installé s'il manque) et bucket qui suit sur toute la descendance.
      def move
        recording = find_recording
        # T-g — parité interface ↔ API (2026-10-05) : une TÂCHE se déplace vers
        # une LISTE (ou un groupe), du même projet ou d'un autre — le geste de
        # l'écran (`move_to_list!`), destination résolue dans ce qu'on peut ouvrir.
        if params[:destination_parent_id].present?
          liste = openable_recordings.where(recordable_type: Recording::TODO_CONTAINER_TYPES)
                                     .find(params[:destination_parent_id])
          begin
            recording.move_to_list!(liste, actor: Current.user)
          rescue ArgumentError => e
            # La garde du modèle (seule une tâche de liste se déplace ainsi).
            return render_error("not_movable", :unprocessable_content, type: recording.recordable_type, reason: e.message)
          end
          return render json: RecordingResource.new(recording.reload).serialize
        end
        # Une LIGNE D'HEURES n'a pas d'outil : elle change de projet par son
        # propre geste (`Timesheet#deplacer_vers!`), qui porte ses gardes.
        if recording.recordable_type == "Timesheet"
          cible = openable_projects.find(params.require(:target_project_id))
          begin
            recording.recordable.deplacer_vers!(cible, par: Current.user)
          rescue Timesheet::DeplacementRefuse => e
            statut = %i[admins_only read_only_project].include?(e.code) ? :forbidden : :unprocessable_content
            return render_error(e.code.to_s, statut)
          end
          return render json: RecordingResource.new(recording.reload).serialize
        end
        return render_error("not_movable", :unprocessable_content, type: recording.recordable_type) unless recording.movable?

        cible = openable_projects.find(params.require(:target_project_id))
        recording.move_to_project!(cible, actor: Current.user)
        render json: RecordingResource.new(recording.reload).serialize
      end

      # Copier vers un autre projet. Seuls le message et le document : pour un
      # téléversement, une carte ou un événement daté, « copier » demanderait des
      # décisions qu'on ne peut pas prendre à la place de l'auteur.
      def copy
        recording = find_recording
        # T-h / #648 — parité interface ↔ API (2026-10-05) : une TÂCHE se copie
        # vers un conteneur (liste ou groupe), une LISTE vers un todoset —
        # commentaires en option. Le type de destination se lit dans la table du
        # modèle, jamais dans l'id fourni.
        if params[:destination_parent_id].present?
          types = recording.recordable_type == "Todo" ? Recording::TODO_CONTAINER_TYPES : [ Recording::COPY_DESTINATION_TYPE[recording.recordable_type] ].compact
          return render_error("not_copyable", :unprocessable_content, type: recording.recordable_type) if types.empty?

          destination = openable_recordings.where(recordable_type: types).find(params[:destination_parent_id])
          copie = recording.copy_into!(destination, actor: Current.user,
                                                    include_comments: ActiveModel::Type::Boolean.new.cast(params[:include_comments]) || false)
          return render json: RecordingResource.new(copie).serialize, status: :created
        end
        return render_error("not_copyable", :unprocessable_content, type: recording.recordable_type) unless recording.copyable?

        cible = openable_projects.find(params.require(:target_project_id))
        copie = recording.copy_to_project!(cible, actor: Current.user)
        render json: RecordingResource.new(copie).serialize, status: :created
      end

      # ISC-441 / #549 — fusionner deux fiches Contacts : le {id} SURVIT, la
      # fiche `merged_recording_id` disparaît (irréversible, comme l'écran).
      # Les règles (même hub, même type, jamais soi-même) vivent au MODÈLE
      # (`Contact#merge_into!`) — on ne les réécrit pas ici.
      def merge_contact
        recording = find_recording
        autre = openable_recordings.find(params.require(:merged_recording_id))
        unless recording.recordable_type == "Contact" && autre.recordable_type == "Contact"
          return render_error("not_a_contact", :unprocessable_content)
        end

        Contact.transaction_rejouable { recording.recordable.reload.merge_into!(autre.recordable.reload, actor: Current.user) }
        render json: RecordingResource.new(recording.reload).serialize
      rescue Contact::MergeError => e
        render_error("merge_refused", :unprocessable_content, message: e.message)
      end

      # Phase 12 T1 (ISC-818/822) — démarrer/terminer une réunion par la spine.
      # Les deux gestes appellent le MODÈLE, qui porte la garde organisateur et
      # la légalité des transitions : l'API n'en réimplémente aucune, et un
      # jeton de non-organisateur reçoit le même refus que l'écran (403).
      def meeting_start = meeting_transition { |entry| entry.start_meeting!(Current.user) }

      def meeting_end = meeting_transition { |entry| entry.end_meeting!(Current.user) }

      # T10 — « cette réunion a eu lieu » : le rattrapage d'un événement passé
      # que personne n'a démarré. Mêmes refus que l'écran, portés par le MODÈLE
      # (403 organizers_only ; 422 meeting_state si la réunion n'est pas passée,
      # est déjà démarrée, ou si les heures proposées ne tiennent pas debout).
      def meeting_held
        meeting_transition do |entry|
          entry.record_past_meeting!(Current.user,
                                     started_at: parse_api_time(params[:meeting_started_at]),
                                     ended_at: parse_api_time(params[:meeting_ended_at]))
        end
      end

      # T9 (ISC-821/822) — le LIEN DE VISIO par la spine. Même régime que les
      # transitions : la garde organisateur vit au modèle, l'API la traduit
      # (403 organizers_only). Deux refus lui sont propres — un lien déjà là
      # (422, sauf `force=true`, l'intention explicite) et « Google n'est pas
      # configuré » (503, avec la liste NOMMÉE de ce qui manque : c'est ce qui
      # permet de diagnostiquer la prod en une seule requête).
      def meeting_link
        meeting_transition do |entry|
          entry.create_meeting_link!(Current.user, force: ActiveModel::Type::Boolean.new.cast(params[:force]))
        end
      end

      # G1 Phase 14 (ISC-1088, #1172) — REJOUER LA POUSSÉE vers Google Agenda.
      #
      # Même service que l'écran (`GoogleCalendar.pousser!`), donc mêmes gardes
      # et mêmes effets : l'API ne réimplémente ni la bascule du hub, ni la
      # lecture de la configuration, ni le choix créer/mettre-à-jour. Les quatre
      # refus se distinguent parce qu'ils appellent quatre gestes différents —
      # allumer la bascule (409), refaire le jeton (422), viser un événement
      # (422), ou attendre que Google aille mieux (502).
      def google_sync
        recording = find_recording
        unless recording.recordable.is_a?(ScheduleEntry)
          return render_error("not_a_schedule_entry", :unprocessable_content, type: recording.recordable_type)
        end
        # Même garde que le lien de visio : la poussée renvoie les invitations
        # à tous les invités, donc réservée aux organisateurs.
        return render_error("organizers_only", :forbidden) unless recording.recordable.actionable_by?(Current.user)

        GoogleCalendar.pousser!(recording.recordable)
        render json: RecordingResource.new(recording.reload).serialize
      rescue GoogleCalendar::Disabled
        # 409 et pas 422 : la demande est valide, c'est l'état du hub qui la
        # refuse — et cet état se change d'un clic dans les réglages.
        render_error("google_sync_disabled", :conflict)
      rescue GoogleCalendar::NotConfigured => e
        render_error("google_not_configured", :unprocessable_content, missing: e.missing)
      rescue GoogleCalendar::ApiError => e
        render_error("google_calendar_error", :bad_gateway, reason: e.message)
      end

      # ── #1160 — LE CYCLE DE VIE D'UN DEVIS, par la spine ────────────────────
      #
      # Trois gestes, trois services partagés avec l'écran (`QuoteDispatch`,
      # `QuoteAcceptance`, `QuoteVersioning`) : l'API ne réimplémente rien, elle
      # emprunte la même porte qu'un clic. Le style de chemin est celui des
      # gestes de spine déjà là (`meeting_start`, `meeting_held`) — un préfixe
      # plat, pas un second niveau de ressource.
      def quote_send
        quote_gesture do |recording|
          holder = QuoteDispatch.call(recording, actor: Current.user,
                                                 on: params[:sent_on].presence,
                                                 notify: notify_param)
          # « À qui c'est parti » — ou l'aveu que ça n'est parti à personne, la
          # même alerte que l'écran affiche quand le design n'a pas de porteur.
          extra = if holder
            { "sent_to" => { "name" => holder.contact.nom_civil, "email" => holder.contact.email } } # #1176 (ISC-1104)
          else
            { "sent_to" => nil, "warning" => "no_holder" }
          end
          render json: recording_payload(recording.reload).merge(extra)
        end
      rescue QuoteDispatch::NotSendable
        render_error("already_accepted", :unprocessable_content)
      end

      def quote_accept
        quote_gesture do |recording|
          # `accepted_on` date un accord reçu ailleurs ; il ne déplace jamais une
          # date déjà posée (`Quote#accept!` garde la première) — c'est ce qui
          # rend le geste idempotent, recette Administratio comprise.
          quote = QuoteAcceptance.call(recording, via: "team", actor: Current.user,
                                                  on: params[:accepted_on].presence)
          render json: recording_payload(recording.reload).merge("revenue_id" => quote.revenue_id)
        end
      end

      def quote_new_version
        quote_gesture do |recording|
          version = QuoteVersioning.call(recording, actor: Current.user)
          render json: RecordingResource.new(version).serialize, status: :created
        end
      end

      # ISC-1045 (#1161) — ANNULER sans supprimer, et RÉTABLIR. Même patron que
      # les transitions de réunion : ScheduleEntry seulement (sinon 422), refus
      # du modèle traduits en 422 `meeting_state` avec leur raison. La trace
      # d'activité et les notifications partent du modèle — l'API n'en recopie
      # aucune, sinon l'écran et le jeton diraient deux choses différentes.
      def cancel
        meeting_transition { |entry| entry.cancel!(Current.user, reason: params[:reason]) }
      end

      def uncancel
        meeting_transition { |entry| entry.reinstate!(Current.user) }
      end

      # ISC-363 — parité interface ↔ API (2026-10-05) : archiver EN BLOC, comme
      # l'écran. `archive!` seul laissait les enfants (cartes d'une colonne,
      # tâches d'une liste) actifs sous un parent invisible ; le timbre commun
      # rend la restauration exacte.
      def archive
        recording = find_recording
        recording.archive_with_children!
        render json: RecordingResource.new(recording.reload).serialize
      end

      def restore
        recording = find_recording
        recording.restore_with_children!
        render json: RecordingResource.new(recording.reload).serialize
      end

      private

      def refuse_impersonation!
        return if performed? || Current.impersonation.nil?

        render_error("impersonation_refused", :forbidden, message: I18n.t("meeting_link.erreur_impersonation"))
      end

      # #1160 — LE TRONC COMMUN DES TROIS GESTES DU DEVIS : la porte, puis le
      # droit d'écrire. Les deux questions dans l'ordre de la règle de refus du
      # design (cf. `ConceptionEditorRole`) —
      #
      #   1. « ce design existe-t-il pour toi ? » → `Project.design_coordination_for`,
      #      404 sinon (un devis d'un autre hub, d'un design classé, ou d'un
      #      chantier qu'on ne coordonne pas : jamais 403, qui confirmerait
      #      l'existence) ;
      #   2. « as-tu le droit d'écrire ? » → `ConceptionWriteAccess`, la MÊME
      #      décision que l'écran, rendue ici en 403 + code machine.
      #
      # `not_a_quote` vient après, une fois le recording atteint : c'est une
      # erreur d'appel, pas un refus d'accès.
      def quote_gesture
        recording = design_recording!
        unless recording.recordable.is_a?(Quote)
          return render_error("not_a_quote", :unprocessable_content, type: recording.recordable_type)
        end

        refusal = ConceptionWriteAccess.new(user: Current.user, hub: Current.hub,
                                            design_id: recording.bucket_id).write_refusal
        return render_error(refusal.to_s, :forbidden) if refusal

        yield recording
      end

      # La borne est le SCOPE DE PROJETS — hub ∩ design ∩ coordonné —, jamais un
      # post-filtrage Ruby. Même porte que `Conceptio::BaseController`.
      def design_recording!
        designs = Project.design_coordination_for(Current.user, Current.hub)
        Recording.in_hub(Current.hub).active.where(bucket_id: designs.select(:id)).find(params[:id])
      end

      # Alba rend une chaîne JSON ; les gestes du devis y ajoutent un champ hors
      # du recording (à qui c'est parti, quelle recette). Même détour que
      # `Api::V1::SearchController`.
      def recording_payload(recording) = JSON.parse(RecordingResource.new(recording).serialize)

      # `notify` — défaut VRAI : le comportement de l'écran reste le défaut de
      # l'API. `false` sert le cas nommé par l'issue — enregistrer un envoi fait
      # hors de l'app (une offre PDF partie par courriel) sans réexpédier.
      def notify_param
        return true unless params.key?(:notify)
        ActiveModel::Type::Boolean.new.cast(params[:notify]) || false
      end

      # Phase 12 T1 — le tronc commun des deux transitions de réunion : trouver
      # le recording visible, vérifier la nature, traduire les refus du modèle.
      def meeting_transition
        recording = find_recording
        unless recording.recordable.is_a?(ScheduleEntry)
          return render_error("schedule_entry_only", :unprocessable_content, type: recording.recordable_type)
        end

        yield recording.recordable
        render json: RecordingResource.new(recording.reload).serialize
      rescue ScheduleEntry::NotOrganizerError
        render_error("organizers_only", :forbidden)
      rescue ScheduleEntry::NotAMeeting
        # ISC-1261 (#1255) — un refus NOMMÉ et distinct : le client doit pouvoir
        # dire « cet événement n'est pas une réunion » de « je n'ai pas le droit »
        # et de « ce n'est pas le bon moment ».
        render_error("not_a_meeting", :unprocessable_content)
      rescue ScheduleEntry::MeetingStateError => e
        render_error("meeting_state", :unprocessable_content, reason: e.message)
      rescue ScheduleEntry::MeetingLinkError => e
        render_error("meeting_link_exists", :unprocessable_content, reason: e.message)
      rescue GoogleMeet::NotConfigured => e
        # 503 et pas 500 : rien n'est cassé, la visio n'est simplement pas
        # branchée. La liste dit NOMMÉMENT ce qu'il manque — jamais un secret,
        # seulement des chemins et des noms de variables.
        render_error("google_meet_unavailable", :service_unavailable, missing: e.missing)
      rescue GoogleMeet::ApiError => e
        render_error("google_meet_error", :bad_gateway, reason: e.message)
      end

      # Une heure proposée par un client : nil quand elle est absente ou
      # illisible — le modèle retombe alors sur les horaires PRÉVUS de
      # l'événement, qui sont la seule chose plausible qu'on sache.
      def parse_api_time(value)
        return nil if value.blank?
        Time.zone.parse(value.to_s)
      rescue ArgumentError, TypeError
        nil
      end

      # Champs communs (title) et champs du recordable quand il les porte (body, due_on
      # pour Todo et Card). Renvoie true si quelque chose a bougé — donc si l'update
      # mérite son événement d'activité.
      def subscription_target(recording)
        return Current.user if params[:user_id].blank?

        projet = recording.bucket
        return nil unless projet.respond_to?(:mentionable_users)

        projet.mentionable_users.find_by(id: params[:user_id])
      end

      def update_fields(recording, recordable)
        touched = false

        if params.key?(:title)
          recording.update!(title: recordable.is_a?(RetroNote) ? params[:title].to_s.squish : params[:title])
          touched = true
        end
        if params.key?(:body) && recordable.respond_to?(:body)
          if recordable.is_a?(Comment)
            # Parité interface ↔ API — la correction d'un commentaire recalcule
            # ses @mentions, comme à l'écran (`CommentPosting.edit!`). Les fichiers
            # joints que l'éditeur de l'app renvoie sont résolus comme pour un
            # message : gardés, neufs (envoi direct) ou retirés.
            corps = CorpsRicheAvecPieces.resoudre(params[:body], user: Current.user, hub: Current.hub,
                                                                 existants: CorpsRicheAvecPieces.sgids_de(recordable.body))
            CommentPosting.edit!(recording, actor: Current.user, body: corps, hub: Current.hub)
          else
            # Parité interface ↔ API — un document garde sa version d'avant.
            recordable.snapshot_version!(Current.user) if recordable.is_a?(Document)
            recordable.update!(body: params[:body])
          end
          touched = true
        end
        # ISC-1152 — la zone réservée du Builder. La garde de scope est tombée
        # plus haut (`update`) : ici, il ne reste qu'à écrire.
        if params.key?(:builder_notes) && recordable.is_a?(BuilderRequest)
          recordable.update!(builder_notes: params[:builder_notes].to_s)
          touched = true
        end
        if params.key?(:due_on) && recordable.respond_to?(:due_on)
          recordable.update!(due_on: params[:due_on].presence)
          touched = true
        end
        # 2026-10-27 — les champs d'une rétro (fiche projet, AAR, checklist…),
        # par la même porte que l'écran (`Retrospective#apply_fields!`).
        if recordable.is_a?(Retrospective)
          champs = params.permit(:kind, :held_on, :facilitator_id, :follow_up_on, *Retrospective::TEXT_FIELDS,
                                 project_sheet: Retrospective::SHEET_ROWS.index_with { Retrospective::SHEET_COLUMNS },
                                 aar: Retrospective::AAR_AXES.index_with { Retrospective::AAR_COLUMNS },
                                 checklist: Retrospective::CHECKLIST_ITEMS,
                                 follow_up_observations: Retrospective::OBSERVATIONS)
          if champs.to_h.any?
            recordable.apply_fields!(champs)
            touched = true
          end
        end
        # 2026-10-27 — voter (ou retirer son vote) pour une piste KISS, au nom de
        # la personne du jeton ; 3 gommettes par rétro, comme à l'écran.
        if params.key?(:voted) && recordable.is_a?(RetroNote)
          unless recordable.vote!(Current.user, on: ActiveModel::Type::Boolean.new.cast(params[:voted]) || false)
            raise ActiveRecord::RecordInvalid.new(recordable.tap { _1.errors.add(:base, :no_votes_left, count: Retrospective::VOTES_PER_PERSON) })
          end
          touched = true
        end
        # ISC-445 — le compte-rendu d'un événement s'écrit aussi par l'API : c'est
        # ce qui permet de déverser une retranscription depuis un script ou un
        # agent, sans repasser par l'écran.
        if params.key?(:minutes) && recordable.is_a?(ScheduleEntry)
          recordable.update!(minutes: params[:minutes])
          touched = true
        end
        # ISC-1261 (#1255) — LE MODE RÉUNION par l'API, par la MÊME porte que
        # l'écran (`set_meeting_mode!`) : mêmes refus — 403 `organizers_only`
        # hors organisateurs, 422 `meeting_running` pendant une réunion en
        # cours. On n'appelle que si la valeur CHANGE, pour qu'un PATCH qui
        # renvoie l'état courant reste neutre (et idempotent).
        if params.key?(:meeting_mode) && recordable.is_a?(ScheduleEntry)
          voulu = ActiveModel::Type::Boolean.new.cast(params[:meeting_mode]) || false
          if voulu != recordable.meeting_mode?
            recordable.set_meeting_mode!(voulu, Current.user)
            touched = true
          end
        end
        # Phase 12 T1 (ISC-822) — le TYPE de réunion par l'API : un id de type du
        # hub, ou un nom (`meeting_type_name`) qui RETROUVE un type existant (422
        # `unknown_meeting_type` sinon : les types se créent dans les Réglages du
        # hub, 2026-11-27). La garde (types du hub porteur uniquement) vit sur le
        # modèle ; clé présente et vide = retrait.
        if (params.key?(:meeting_type_id) || params[:meeting_type_name].present?) && recordable.is_a?(ScheduleEntry)
          recordable.assign_meeting_type!(id: params[:meeting_type_id], name: params[:meeting_type_name])
          touched = true
        end
        # #746 — QUI ORGANISE, par l'API. Même sémantique de REMPLACEMENT que les
        # assignés : envoyer une liste vide retire tout le monde, et le geste est
        # idempotent. La désignation par l'API abonne aussi, comme par l'écran —
        # le geste ne doit pas dépendre de la porte empruntée.
        if params.key?(:organizer_ids) && recordable.is_a?(ScheduleEntry)
          nouveaux = recordable.designate_organizers!(params[:organizer_ids])
          if nouveaux.any?
            nouveaux.each { |u| recording.subscribe!(u) }
            touched = true
          end
        end
        # #600 — on REMPLACE la liste (PATCH), comme le geste `assignees` : envoyer
        # une liste vide retire tout le monde, et le geste reste idempotent.
        if params.key?(:completion_watcher_ids) && recordable.is_a?(Todo)
          recordable.completion_watcher_ids = Array(params[:completion_watcher_ids])
          touched = true
        end
        # #601 — poser, changer ou retirer la règle de récurrence. Les gestes qui
        # en découlent (re-génération des occurrences futures, arrêt de la série)
        # vivent dans `TodoSeries` — la spine ne les réimplémente pas.
        if params.key?(:recurrence) && recordable.is_a?(Todo) && !recordable.instance?
          apply_recurrence(recordable)
          touched = true
        end
        # ISC-602 — les traits d'un calque de croquis se REMPLACENT (PATCH),
        # même sémantique que le canvas : le client envoie le tableau entier,
        # la règle de forme vit au modèle.
        if params.key?(:strokes) && recordable.is_a?(SketchLayer)
          recordable.update!(strokes: raw_strokes)
          touched = true
        end

        touched
      end

      # Le corps JSON arrive en ActionController::Parameters imbriqués : on les
      # rend au modèle en Hash bruts — c'est SA validation qui fait la police.
      def raw_strokes
        Array(params[:strokes]).map { |s| s.respond_to?(:to_unsafe_h) ? s.to_unsafe_h : s }
      end

      # #601 — la règle de récurrence par la spine. Même sémantique qu'à l'écran :
      # "none" arrête la série (occurrences futures non accomplies à la corbeille,
      # la série redevient une tâche ordinaire) ; toute autre règle la (re)pose et
      # re-génère les occurrences futures.
      def apply_recurrence(todo)
        attrs = TodoSeries.recurrence_attributes(
          recurrence: params[:recurrence], due_on: todo.due_on,
          recurrence_until: params.key?(:recurrence_until) ? params[:recurrence_until] : todo.recurrence_until
        )
        if attrs[:recurrence] == "none"
          TodoSeries.new(todo).stop! if todo.series?
          return
        end
        todo.update!(**attrs, recurrence_config: params[:recurrence_config] || todo.recurrence_config)
        TodoSeries.new(todo).requeue!
      end

      # `complete!` pose lui-même l'événement « completed » (et le completer) ; la
      # réouverture n'en posait aucun — on l'ajoute ici pour que le journal d'activité
      # raconte les deux sens.
      def apply_completion(recording, todo)
        if ActiveModel::Type::Boolean.new.cast(params[:completed])
          todo.complete!(by: Current.user) unless todo.completed?
        elsif todo.completed?
          todo.reopen!
          recording.record_event!(actor: Current.user, action: "reopened")
        end
      end

      # ISC-35 — create a Contact in the current hub; its callback creates the
      # Recording in the hub's HQ project. Returns that recording.
      def create_contact
        contact = Current.hub.contacts.create!(
          kind: params[:kind].presence || "person",
          first_name: params[:first_name], last_name: params[:last_name],
          organisation_name: params[:organisation_name], email: params[:email],
          phone: params[:phone], linkedin_url: params[:linkedin_url], region: params[:region]
        )
        recording = contact.recording
        return render_error("hq_missing", :unprocessable_content) unless recording
        recording.subscribe!(Current.user)
        recording.record_event!(actor: Current.user, action: "created")
        render json: RecordingResource.new(recording).serialize, status: :created
      end

      # Les tâches assignées à cet utilisateur. L'isolation hub tient d'elle-même :
      # la sous-requête est croisée avec `Recording.in_hub` — une assignation dans un
      # autre hub ne remonte aucun recording visible ici.
      def assigned_todo_ids = TodoAssignment.where(user_id: params[:assigned_to]).select(:todo_id)

      # ISC-374 — `visible_recordings` et non `in_hub` : un recording d'un projet
      # `invite_only` dont on n'est pas membre sort du scope, donc `find` lève
      # RecordNotFound → 404. Jamais 403 : un 403 confirmerait qu'il existe.
      #
      # #1170 (ISC-1071/1072) — CETTE RÈGLE A CHANGÉ DE FONDEMENT le 2026-09-09,
      # et il faut le lire en entier. « Un 403 confirmerait qu'il existe » valait
      # tant qu'un `invite_only` était secret. Il ne l'est plus : tout membre du hub
      # a le droit de le lire (« il n'y aurait pas de projet secret dans
      # Terranova »). Répondre 404 à qui vient de lire l'élément à l'écran serait
      # désormais le mensonge. La RÉSOLUTION s'élargit donc, et le refus d'écriture
      # remonte de `ProjectWriteGuarded` en 403 `read_only_project`.
      #
      # L'INDEX, LUI, NE BOUGE PAS (`visible_recordings.active`, plus haut) : la
      # recherche et les listes de l'API restent bornées à l'appartenance
      # (ISC-1073). Un projet d'un AUTRE hub reste un 404 — `openable_recordings`
      # est borné au hub courant.
      def find_recording = openable_recordings.find(params[:id])

      # Le Playbook : lire une page non publiée, ou toucher à une page, demande
      # d'en être éditeur (admin du hub ou co-auteur du chapitre) ; toucher à un
      # chapitre ou restaurer demande d'être admin du hub.
      def garde_du_playbook
        recording = Recording.find_by(id: params[:id])
        return unless recording&.recordable_type&.start_with?("Playbook")

        hub = recording.bucket.hub
        lecture = request.get? || %w[comments subscribe unsubscribe boost unboost bookmark unbookmark read].include?(action_name)
        permis = if recording.recordable_type == "PlaybookPage"
          if action_name == "restore" then Playbook.gestionnaire?(Current.user, hub)
          elsif lecture then playbook_lisible?(recording)
          else recording.recordable.editable_by?(Current.user)
          end
        else
          lecture || Playbook.gestionnaire?(Current.user, hub)
        end
        render_error("forbidden", :forbidden, type: recording.recordable_type) unless permis
      end

      def playbook_creation_permise?(type, parent)
        return Playbook.gestionnaire?(Current.user, current_hub) if type == "PlaybookChapter"

        parent&.recordable_type == "PlaybookChapter" && parent.recordable.editable_by?(Current.user)
      end

      # #1170 — même arbitrage que `find_recording` : on résout, le modèle refuse.
      def parent_recording = params[:parent_id].present? ? openable_recordings.find(params[:parent_id]) : nil

      # Le nom d'origine du fichier téléversé, quand il en a un. Un appelant peut
      # poster autre chose qu'un fichier multipart sous la clé `file` ; on ne veut
      # pas d'un titre `"#<String>"` ni d'un NoMethodError pour autant.
      def uploaded_filename(file) = file.respond_to?(:original_filename) ? file.original_filename : nil
    end
  end
end
