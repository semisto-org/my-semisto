module Api
  module V1
    # v2 : l'équipe d'une mission des Food Forest Heroes, dans l'Espace Membre.
    # Ce que fait `MySemisto::MissionTeamController` en v1, par la MÊME règle
    # (`MissionEquipe`, que les deux appellent) :
    #   show        → ce que l'écran de gestion lit : candidats à confier,
    #                 projets du hub, heures qui attendent un ok, enveloppe ;
    #   assign / unassign → un admin du hub confie la mission (la personne reçoit
    #                 un e-mail) ou retire un appel pas encore accepté ;
    #   engagement / accept_engagement → la personne lit la note d'organisation
    #                 (loi du 3 juillet 2005) et l'accepte : elle devient Hero ;
    #   link_project → un admin relie un projet du hub, ou le crée en un clic ;
    #   clear_flag  → le référent (ou un admin) dit ok à des heures au-delà du
    #                 temps prévu ;
    #   envelope    → le référent agrandit le temps prévu (un admin le règle).
    #
    # Les gestes qui écrivent à quelqu'un (confier, relier un projet) ou qui
    # touchent aux Semos (dire ok à des heures, l'enveloppe) sont ceux de
    # l'écran : `require_screen!` (403 `screen_only` pour un jeton). Tous sont
    # refusés en prise d'identité (403 `impersonation_refused`), sauf la LECTURE
    # de la note d'engagement. Personne ne dit ok à ses propres heures : 403
    # `own_flag`, y compris le référent et un admin, y compris en empruntant une
    # identité (`SemosFlag#clear!`, la règle de Michael du 2026-12-04).
    class MyMissionTeamController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      include MyMissionsAccess

      before_action :refuse_impersonation!, except: %i[show engagement]
      before_action :load_mission
      before_action :require_mission_admin!, only: %i[assign unassign link_project]
      before_action :require_reviewer!, only: %i[clear_flag envelope]
      before_action :require_screen!, only: %i[assign accept_engagement link_project clear_flag envelope]
      before_action :require_team_access!, only: :show

      rescue_from SemosFlag::OwnFlag do |e|
        render_error("own_flag", :forbidden, message: e.message)
      end

      def show
        render json: { mission_team: team_json }
      end

      def assign
        member = Member.find_by(id: params[:member_id])
        return render_error("member_required", :unprocessable_content, message: I18n.t("missions.team.pick_someone")) unless member
        assignment = equipe.assign(member)
        return render_refused(assignment) unless assignment.persisted?
        done(I18n.t("missions.team.assigned", name: member.display_name), status: :created)
      end

      def unassign
        assignment = equipe.unassign(params[:assignment_id])
        return render_not_found unless assignment
        done(I18n.t("missions.team.unassigned", name: assignment.member.display_name))
      end

      def engagement
        assignment = @mission.assignment_of(@missions.member)
        return render_not_found unless assignment
        render json: { engagement: engagement_json(assignment) }
      end

      def accept_engagement
        return render_not_found unless @mission.assignment_of(@missions.member)
        unless ActiveModel::Type::Boolean.new.cast(params[:engagement])
          return render_error("engagement_required", :unprocessable_content, message: I18n.t("missions.engagement.tick_required"))
        end
        equipe.accept_engagement
        done(I18n.t("missions.engagement.welcome"))
      end

      def link_project
        project = equipe.link_project(project_id: params[:project_id], create: ActiveModel::Type::Boolean.new.cast(params[:create]) == true)
        return render_error("project_missing", :unprocessable_content, message: I18n.t("missions.team.project_missing")) unless project
        done(I18n.t("missions.team.project_linked", name: project.name))
      end

      def clear_flag
        return render_not_found unless equipe.clear_flag(params[:flag_id])
        done(I18n.t("missions.hours.cleared"))
      end

      def envelope
        result = equipe.set_envelope(params[:hours_envelope], admin: admin?)
        if result == MissionEquipe::ONLY_ENLARGE
          render_error("only_enlarge", :unprocessable_content, message: I18n.t("missions.hours.only_enlarge"))
        elsif result
          done(I18n.t("missions.hours.envelope_updated"))
        else
          render_refused(@mission)
        end
      end

      private

      def equipe = @equipe ||= MissionEquipe.new(@mission, @missions.member)
      def admin? = @missions.admin_of?(@mission)
      def reviewer? = equipe.can_review_hours?(admin: admin?)

      # Comme la v1 : une mission publique, ou de n'importe quel statut pour
      # l'admin de son hub ; les autres n'existent pas.
      def load_mission
        return if performed?
        @mission = @missions.find(params[:id])
        render_not_found unless @mission && (@mission.publicly_visible? || admin?)
      end

      def require_mission_admin!
        render_not_found unless performed? || admin?
      end

      def require_reviewer!
        render_not_found unless performed? || reviewer?
      end

      # L'écran de gestion : l'admin du hub, ou le référent (les heures).
      def require_team_access!
        render_not_found unless performed? || admin? || reviewer?
      end

      # La réponse d'un geste : la mission relue comme l'écran la lit, ce que
      # l'écran de gestion lit, et la phrase de la v1.
      def done(notice, status: :ok)
        @mission.reload
        render json: { member_mission: @missions.show(@mission), mission_team: team_json, notice: notice }, status: status
      end

      def team_json
        admin = admin?
        live = @mission.assignments.select(&:live?)
        taken = live.map(&:member_id)
        json = {
          mission: { id: @mission.id, title: @mission.title, role: @mission.role?, project: project_json },
          admin: admin,
          can_review: reviewer?,
          places: @mission.places,
          free_places: @mission.free_places,
          team: live.map { |a| { id: a.id, status: a.status, member: person(a.member) } }
        }
        if admin
          # Ceux qui ont levé la main d'abord, puis les membres du hub.
          interested = @mission.interests.includes(:member).map(&:member)
          candidates = (interested + MissionEquipe.hub_members(@mission.hub_id)).uniq.reject { taken.include?(_1.id) }
          json[:candidates] = candidates.map { person(_1) }
          json[:projects] = Project.where(hub_id: @mission.hub_id).active.where(is_template: false).order(:name).map { { id: _1.id, name: _1.name } }
        end
        json[:hours] = hours_json if reviewer?
        json
      end

      def project_json
        @mission.project && { id: @mission.project.id, name: @mission.project.name }
      end

      # Les heures retenues par la nuit, et le temps prévu. `own` : la ligne est
      # celle de la personne qui lit, qui ne peut pas la valider.
      def hours_json
        flags = equipe.pending_flags.includes(timesheet: { user: :member }).order(:worked_on)
        {
          envelope: @mission.hours_envelope&.to_f,
          envelope_label: I18n.t(@mission.role? ? "missions.hours.envelope_label_month" : "missions.hours.envelope_label_total"),
          only_enlarge: !admin?,
          flags: flags.map do |flag|
            { id: flag.id, who: flag.timesheet&.user&.member&.display_name, line: flag.line_label,
              own: flag.own_for?(@missions.member.user), own_text: I18n.t("missions.hours.own_flag") }
          end
        }
      end

      def engagement_json(assignment)
        keys = %w[organisation purpose insurance costs discretion leave]
        {
          mission: { id: @mission.id, title: @mission.title },
          title: I18n.t("missions.engagement.title"),
          intro: I18n.t("missions.engagement.intro", title: @mission.title),
          note_title: I18n.t("missions.engagement.note_title"),
          note: keys.map { |k| { title: I18n.t("missions.engagement.note.#{k}.title"), text: I18n.t("missions.engagement.note.#{k}.text") } },
          tick: I18n.t("missions.engagement.tick"),
          state: assignment.pending? ? "pending" : "active",
          accepted: assignment.pending? ? nil : I18n.t("missions.engagement.accepted_on", date: I18n.l(assignment.engagement_accepted_at.to_date, format: :long))
        }
      end
    end
  end
end
