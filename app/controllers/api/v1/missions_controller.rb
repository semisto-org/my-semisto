module Api
  module V1
    # 2026-11-03 — les missions des Food Forest Heroes par jeton : celles du
    # hub du jeton, comme le membre les voit dans My Semisto (les archivées et
    # propositions pour un admin du hub seulement), avec la même recherche et
    # le même filtre par chantier.
    #
    # 2026-11-04 — étape 10, l'API complète (ISC-1611). Les gestes de l'écran,
    # avec les mêmes gardes :
    #   create   → un admin publie une mission ; un membre propose une idée ;
    #   update   → un admin la corrige (texte, résultats, indicateurs, photos) ;
    #   interest → lever la main, la baisser ;
    #   updates  → les nouvelles du mois (un Hero, le référent, un admin) ;
    #   vote     → soutenir une idée proposée, retirer son soutien ;
    #   thanks   → dire merci à un Hero ;
    #   complete / accept / decline → les décisions d'un admin.
    # Ce qui reste à l'écran : confier une mission (le membre accepte lui-même
    # son engagement), la pause, le relais et le retrait d'un Hero.
    class MissionsController < BaseController
      include MissionPhotoUploads

      before_action :set_mission_member
      before_action -> { require_scope!(:projecto) }, except: %i[index show]
      before_action :set_mission, except: %i[index create]
      before_action :require_mission_admin!, only: %i[update complete accept decline]

      LIMIT = 100

      def index
        scope = missions.in_category(params[:category].presence_in(Mission::CATEGORIES)).matching(params[:q].to_s.first(100))
        status = params[:status].presence_in(Mission::STATUSES)
        scope = status ? scope.where(status: status) : scope.publicly_visible
        limit = params[:limit].present? ? params[:limit].to_i.clamp(1, LIMIT) : 50
        offset = [ params[:offset].to_i, 0 ].max
        total = scope.count
        page = scope.includes(:interests, :votes).for_listing.offset(offset).limit(limit)
        render json: { missions: page.map { mission_json(_1) }, total: total, limit: limit, offset: offset }
      end

      def show
        render json: { mission: mission_json(@mission, detail: true) }
      end

      # Un admin du hub publie (statut au choix, « open » par défaut) ; un
      # membre propose une idée (titre, description, chantier, durée), que les
      # admins valident ou classent.
      def create
        return render_error("not_found", :not_found) unless member_hub?
        mission = if admin?
          Mission.new(attributes(Mission::EDITABLE_ATTRIBUTES).merge(hub: current_hub, created_by: @member))
        else
          Mission.new(attributes(Mission::PROPOSAL_ATTRIBUTES).merge(hub: current_hub, created_by: @member,
                                                                     status: "proposed", proposed_at: Time.current))
        end
        if admin?
          resolved = with_resolved_photos(mission, rows) or return
          mission.assign_rows(**resolved)
        end
        return render_invalid(mission) unless mission.save
        remember_default_referent(mission) if admin?
        MissionMailer.proposal(mission).deliver_later if mission.proposed?
        render json: { mission: mission_json(mission, detail: true) }, status: :created
      end

      # Par clé présente. `outcomes`, `indicators` et `photos` (tableaux)
      # remplacent la liste entière : une ligne garde son `id` pour rester ;
      # une photo nouvelle porte `image` (un `signed_id` de /direct_uploads).
      def update
        @mission.assign_attributes(attributes(Mission::EDITABLE_ATTRIBUTES))
        resolved = with_resolved_photos(@mission, rows) or return
        @mission.assign_rows(**resolved)
        return render_invalid(@mission) unless @mission.save
        remember_default_referent(@mission)
        render json: { mission: mission_json(@mission.reload, detail: true) }
      end

      def interest
        return render_error("mission_not_open", :unprocessable_entity) unless @mission.open?
        interest = @mission.interests.find_or_initialize_by(member: @member)
        interest.note = params[:note] if params.key?(:note)
        return render_invalid(interest) unless interest.save
        WelcomeQuest.new(@member).award_if_complete!
        render json: { mission: mission_json(@mission.reload, detail: true) }
      end

      def withdraw_interest
        @mission.interests.where(member: @member).destroy_all
        head :no_content
      end

      def create_update
        return render_error("not_a_hero", :forbidden) unless @mission.can_post_update?(@member, admin: admin_of_mission?)
        update = @mission.updates.new(author: @member, body: params[:body_html].presence || params[:body])
        update.photo.attach(params[:photo]) if params[:photo].present?
        return render_invalid(update) unless update.save
        render json: { update: update_json(update) }, status: :created
      end

      def vote
        return render_error("not_a_proposal", :unprocessable_entity) unless @mission.proposed?
        vote = @mission.votes.find_or_initialize_by(member: @member)
        return render_invalid(vote) unless vote.save
        render json: { mission: mission_json(@mission.reload, detail: true) }
      end

      def unvote
        @mission.votes.where(member: @member).destroy_all
        head :no_content
      end

      def thank
        hero = @mission.assignments.active.find_by(member_id: params[:to_member_id])&.member
        return render_error("not_a_hero", :not_found) unless hero
        thanks = MissionThank.new(mission: @mission, from_member: @member, to_member: hero, note: params[:note].to_s.first(280))
        return render_invalid(thanks) unless thanks.save
        render json: { thanks: { id: thanks.id, to: person(hero), note: thanks.note, created_at: thanks.created_at } }, status: :created
      end

      def complete
        heroes = @mission.completed? ? [] : @mission.complete!(by: @member)
        heroes.each { |a| MissionMailer.accomplished(a).deliver_later }
        render json: { mission: mission_json(@mission.reload, detail: true) }
      end

      def accept
        return render_error("not_a_proposal", :unprocessable_entity) unless @mission.proposed?
        @mission.update!(status: "open", decision_note: params[:note].to_s.strip.first(2000).presence)
        MissionMailer.proposal_accepted(@mission).deliver_later
        render json: { mission: mission_json(@mission, detail: true) }
      end

      def decline
        return render_error("not_a_proposal", :unprocessable_entity) unless @mission.proposed?
        @mission.update!(status: "archived", decision_note: params[:note].to_s.strip.first(2000).presence)
        MissionMailer.proposal_declined(@mission).deliver_later
        render json: { mission: mission_json(@mission, detail: true) }
      end

      private

      def set_mission_member
        @member = Current.user.member
        render_error("not_a_member", :forbidden) unless @member
      end

      def member_hub? = Mission.hub_ids_for(@member).include?(current_hub.id)
      def admin? = member_hub? && NotebookTeamMember.admin_hub_ids(@member).include?(current_hub.id)
      def admin_of_mission? = admin?

      # Les membres lisent les missions publiques et les idées proposées (pour
      # les soutenir) ; l'admin du hub lit tout.
      def missions
        scope = Mission.where(hub: current_hub)
        return scope.none unless member_hub?
        admin? ? scope : scope.where(status: Mission::MEMBER_STATUSES)
      end

      def set_mission
        return if performed?
        @mission = missions.find_by(id: params[:id])
        render_error("not_found", :not_found) unless @mission
      end

      def require_mission_admin!
        return if performed?
        render_error("forbidden", :forbidden) unless admin?
      end

      # Les champs voyagent à plat ou sous `mission` (le JSON est aussi
      # enveloppé par Rails sous `mission`, sans les clés qui ne sont pas des
      # colonnes) : les deux se lisent, `mission` l'emporte.
      def source
        @source ||= begin
          flat = params.except(:mission, :id, :controller, :action, :format)
          wrapped = params[:mission].is_a?(ActionController::Parameters) ? params[:mission].to_unsafe_h : {}
          ActionController::Parameters.new(flat.to_unsafe_h.merge(wrapped))
        end
      end

      def attributes(allowed)
        attrs = source.permit(*allowed).to_h
        attrs["description"] = source[:description_html] if allowed.include?(:description) && source.key?(:description_html)
        if attrs.key?("referent_id") && attrs["referent_id"].present?
          attrs["referent_id"] = nil unless Member.exists?(id: attrs["referent_id"])
        end
        attrs
      end

      # `default_referent: true` — le référent de cette mission devient celui,
      # par défaut, des missions du hub.
      def remember_default_referent(mission)
        return unless ActiveModel::Type::Boolean.new.cast(source[:default_referent]) && mission.referent
        Mission.set_default_referent!(mission.hub, mission.referent)
      end

      def rows
        %i[outcomes indicators photos].each_with_object({}) do |key, out|
          out[key] = source[key].presence || [] if source.key?(key)
        end
      end

      def render_invalid(record)
        render_error("invalid", :unprocessable_entity, messages: record.errors.full_messages)
      end

      def person(member) = member && { id: member.id, name: member.display_name }

      def update_json(update)
        { id: update.id, author: person(update.author), month: update.month, body_html: update.body&.body&.to_html.to_s,
          body_text: update.body&.to_plain_text.to_s, photo: update.photo.attached?, created_at: update.created_at }
      end

      def mission_json(mission, detail: false)
        json = {
          id: mission.id, title: mission.title, status: mission.status, category: mission.category,
          duration_kind: mission.duration_kind, starts_on: mission.starts_on, ends_on: mission.ends_on,
          places: mission.places, hours_envelope: mission.hours_envelope&.to_f,
          location_kind: mission.location_kind, location: mission.location, first_step: mission.first_step,
          referent: person(mission.referent),
          interested_count: mission.interests.size, votes_count: mission.votes.size,
          published_at: mission.published_at, completed_at: mission.completed_at,
          url: MySemisto::Routing.missions_url("/#{mission.id}")
        }
        return json unless detail
        admin = admin?
        json.merge(
          description_html: mission.description&.body&.to_html.to_s,
          description_text: mission.description&.to_plain_text.to_s,
          proposed_by: (person(mission.created_by) if mission.proposal?),
          decision_note: mission.decision_note,
          voted: mission.voted_by?(@member),
          outcomes: mission.outcomes.map { |o| { id: o.id, title: o.title, achieved_at: o.achieved_at } },
          indicators: mission.indicators.map { |i| { id: i.id, name: i.name, unit: i.unit, target: i.target&.to_f, value: i.value.to_f } },
          # 2026-11-04 — Michael : les affiches A3 se font dans Claude, par le
          # MCP, d'après le Design System de Semisto (plus de page d'impression).
          # Il faut donc les octets : chaque photo et l'écusson portent le
          # bloc fichier habituel (download_url signé, 30 min).
          category_label: I18n.t("missions.categories.#{mission.category}", default: mission.category),
          crest: (FileDownload.payload(mission.crest.blob) if mission.crest.attached?),
          photos: mission.photos.map { |p| { id: p.id, caption: p.caption, file: (FileDownload.payload(p.image.blob) if p.image.attached?) } },
          interests: mission.interests.includes(:member).map { |i| { member: person(i.member), note: i.note, created_at: i.created_at } },
          team: mission.assignments.includes(:member).select(&:live?).map { |a|
            { member: person(a.member), status: a.status, since: a.started_on, paused_until: a.paused_until }
          },
          past_heroes: mission.assignments.includes(:member).select(&:ended?).map { |a|
            { member: person(a.member), end_kind: (admin || a.end_kind != "removed" ? a.end_kind : "handover"),
              ended_at: a.ended_at, reason: (a.end_reason if admin) }
          },
          updates: mission.updates.includes(:author).limit(24).map { update_json(_1) },
          thanks_count: mission.thanks.size
        )
      end
    end
  end
end
