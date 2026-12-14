module Api
  module V1
    # v2 : la vie d'une mission des Food Forest Heroes, côté membre. Ce que font
    # `MySemisto::MissionLifeController` et `MySemisto::HeroesTogetherController#thank`
    # en v1, avec leurs gardes :
    #   create_update / destroy_update → les nouvelles (un mot, une photo), par un
    #                 Hero, le référent ou un admin ; on retire la sienne (un admin
    #                 retire n'importe laquelle) ;
    #   pause / resume → un Hero souffle sans quitter (trois mois au plus) ;
    #   renew         → « Je continue » (rôle, six mois) ;
    #   handover      → passer le relais, avec un mot pour la suite ;
    #   remove        → un admin retire un Hero (motif privé) ;
    #   complete      → un admin déclare la mission accomplie ;
    #   crest         → un admin fait générer (ou refaire) l'écusson, avec Magnific ;
    #   thank         → un membre remercie un Hero, avec un mot.
    #
    # Tous sont des gestes d'un membre EN SON NOM : refusés en prise d'identité
    # (403 `impersonation_refused`). Ceux qui engagent ou qui écrivent à quelqu'un
    # (renouveler, passer le relais, retirer, accomplir : e-mail ou accès au projet)
    # sont ceux de l'écran seul (`require_screen!`, 403 `screen_only` pour un jeton).
    # Un jeton doit porter `projecto`, comme le reste de `/my/missions`.
    class MyMissionLifeController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      include MyMissionsAccess

      before_action :refuse_impersonation!
      before_action :require_screen!, only: %i[renew handover remove complete crest]
      before_action :load_mission
      before_action :require_mission_admin!, only: %i[remove complete crest]
      before_action :load_own_assignment, only: %i[pause resume renew handover]

      def create_update
        return render_not_found unless @mission.can_post_update?(member, admin: admin?)
        return render_error("mission_closed", :unprocessable_content, message: I18n.t("missions.life.closed")) if @mission.completed? || @mission.archived?

        update = @mission.updates.new(author: member, body: update_body)
        attach_photo(update)
        return render_error("invalid", :unprocessable_content, field: field_of(update), message: update.errors.full_messages.to_sentence) unless update.save
        done(I18n.t("missions.updates.saved"), status: :created)
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content, field: "photo")
      end

      def destroy_update
        update = @mission.updates.find_by(id: params[:update_id])
        return render_not_found unless update && (update.author_id == member.id || admin?)
        update.destroy!
        done(I18n.t("missions.updates.deleted"))
      end

      def pause
        date = params[:until].is_a?(String) ? (Date.iso8601(params[:until]) rescue nil) : nil
        return render_error("invalid", :unprocessable_content, field: "until", message: I18n.t("missions.life.pause_invalid")) unless date && @assignment.update(paused_until: date)
        done(I18n.t("missions.life.paused", date: I18n.l(date, format: :long)))
      end

      def resume
        @assignment.resume!
        done(I18n.t("missions.life.resumed"))
      end

      def renew
        @assignment.renew!
        done(I18n.t("missions.life.renewed"))
      end

      def handover
        return render_not_found unless note_ok?(:handover_note)
        @assignment.end!(kind: "handover", by: member, handover_note: params[:handover_note].to_s.first(2000))
        MissionMailer.handover(@assignment).deliver_later
        done(I18n.t("missions.life.handed_over"))
      end

      def remove
        assignment = @mission.assignments.active.find_by(id: params[:assignment_id])
        return render_not_found unless assignment && note_ok?(:reason)
        assignment.end!(kind: "removed", by: member, reason: params[:reason].to_s.first(2000))
        done(I18n.t("missions.life.removed", name: assignment.member.display_name))
      end

      def complete
        return render_error("already_completed", :unprocessable_content) if @mission.completed?
        return render_error("mission_closed", :unprocessable_content, message: I18n.t("missions.life.closed")) unless @mission.open? || @mission.filled?
        @mission.complete!(by: member).each { |a| MissionMailer.accomplished(a).deliver_later }
        done(I18n.t("missions.life.completed"))
      end

      # Étape 7 : la génération part chez Magnific (un coût, une clé). Sans clé, rien ne part
      # et la phrase de la v1 le dit ; en cours, rien ne repart ; un échec dit pourquoi.
      def crest
        return render_not_found if @mission.proposed? # l'écran n'offre pas le geste à une idée proposée
        return render_error("crest_no_key", :unprocessable_content, message: I18n.t("missions.crest.no_key")) unless Magnific::Client.configured?
        return done(I18n.t("missions.crest.pending")) if @mission.crest_status == "pending"
        return render_error("crest_failed", :unprocessable_content, message: I18n.t("missions.crest.failed", error: @mission.reload.crest_error)) unless MissionCrest.new(@mission).start!

        done(I18n.t("missions.crest.started"))
      end

      def thank
        hero = @mission.assignments.active.find_by(member_id: params[:to_member_id])&.member
        return render_not_found unless hero
        return render_error("invalid", :unprocessable_content, field: "note") unless params[:note].nil? || params[:note].is_a?(String)
        thanks = MissionThank.new(mission: @mission, from_member: member, to_member: hero, note: params[:note].to_s.first(280))
        return render_error("invalid", :unprocessable_content, field: field_of(thanks), message: thanks.errors.full_messages.to_sentence) unless thanks.save
        done(I18n.t("missions.together.thanked", name: hero.first_name.presence || hero.display_name), status: :created)
      end

      private

      def member = @missions.member
      def admin? = @missions.admin_of?(@mission)

      # La réponse d'un geste : la mission relue comme l'écran la lit, et la
      # phrase de la v1.
      def done(notice, status: :ok)
        render json: { member_mission: @missions.show(@mission.reload), notice: notice }, status: status
      end

      def update_body
        params[:body].is_a?(String) ? params[:body] : ""
      end

      # La photo d'une nouvelle : un `signed_id` de `POST /direct_uploads`, réservé
      # par moi pour le hub de la mission. Même règle de type et de taille que la v1.
      def attach_photo(update)
        return if params[:photo].blank?
        blob = ApiDirectUpload.blob_for!(params[:photo].to_s, **upload_owner, hub: @mission.hub, purpose: "mission_update_photo")
        update.photo.attach(blob)
      end

      def field_of(record) = record.errors.attribute_names.first.to_s

      # Un champ libre est un texte, ou rien.
      def note_ok?(key) = params[key].nil? || params[key].is_a?(String)

      def load_mission
        return if performed?
        @mission = @missions.find(params[:id])
        render_not_found unless @mission
      end

      # L'admin du hub DE LA MISSION (comme MyMissionTeamController), non de
      # n'importe lequel de mes hubs : le `require_admin!` du concern est plus large.
      def require_mission_admin!
        render_not_found unless performed? || admin?
      end

      def load_own_assignment
        return if performed?
        @assignment = @mission.assignments.active.find_by(member: member)
        render_not_found unless @assignment
      end
    end
  end
end
