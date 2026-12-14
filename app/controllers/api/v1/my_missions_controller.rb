module Api
  module V1
    # v2 : les missions des Food Forest Heroes dans l'Espace Membre
    # (`MissionsMembre`), ce que rendent `MySemisto::MissionsController#index`
    # et `#show`. Un jeton doit porter `projecto`, comme l'accueil membre.
    #
    # Comme la v1 (`require_asbl_member!`) : sans fiche membre, 404 `no_member` ;
    # une fiche qui n'adhère pas à l'association, 403 `not_a_member` (la v1
    # l'envoie sur ses designs), sauf en prise d'identité, qui lit comme le membre.
    #
    # Les gestes du membre sont ceux de la v1 : « Ça m'intéresse » et son mot
    # (`MissionsController#interest` / `#withdraw_interest`), le « +1 » d'une
    # idée (`MissionProposalsController#vote` / `#unvote`). En prise d'identité,
    # ils sont refusés (403 `impersonation_refused`), comme en v1.
    #
    # « Proposer une mission » (`MissionProposalsController#new` / `#create`) et
    # « Mon positionnement » (`HeroProfileController`) : `EcrireAuxMissions`.
    # Proposer est refusé en prise d'identité, même pour ouvrir le formulaire,
    # comme la v1 ; le positionnement se lit alors sans s'écrire.
    #
    # « Mon parcours » (`ParcoursDuHero`, v1 `HeroJourneyController#show`) :
    # l'ouvrir inscrit les badges mérités, sauf en prise d'identité. « Ma
    # semaine » (`HeroesTogetherController#week`) : l'intention privée et
    # l'e-mail du lundi, refusés en prise d'identité.
    class MyMissionsController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }
      before_action :load_missions
      before_action :load_mission, only: %i[show interest withdraw_interest vote unvote]
      before_action :refuse_impersonation!, only: %i[interest withdraw_interest vote unvote week proposal_form propose update_positioning]
      before_action :require_hubs!, only: %i[proposal_form propose]

      def index
        render json: { member_missions: @missions.index(q: params[:q], category: params[:category]) }
      end

      def show
        render json: { member_mission: @missions.show(@mission) }
      end

      # Lever la main, ou changer son mot : seulement sur une mission à pourvoir.
      def interest
        return render_error("mission_closed", :unprocessable_content, message: I18n.t("missions.interest.closed")) unless @mission.open?
        note = params[:note]
        return render_error("invalid", :unprocessable_content) unless note.nil? || note.is_a?(String)
        interest = @mission.interests.find_or_initialize_by(member: @missions.member)
        interest.note = note
        unless interest.save
          return render_error("invalid", :unprocessable_content, message: interest.errors.full_messages.to_sentence)
        end
        badge = WelcomeQuest.new(@missions.member).award_if_complete!
        render json: {
          member_mission: @missions.show(@mission.reload),
          notice: I18n.t(badge&.previously_new_record? ? "missions.quest.badge_won" : "missions.interest.saved")
        }
      end

      def withdraw_interest
        @mission.interests.where(member: @missions.member).destroy_all
        render json: { member_mission: @missions.show(@mission.reload), notice: I18n.t("missions.interest.withdrawn") }
      end

      def vote
        return render_error("not_a_proposal", :unprocessable_content) unless @mission.proposed?
        vote = @mission.votes.find_or_initialize_by(member: @missions.member)
        return render_error("invalid", :unprocessable_content, message: vote.errors.full_messages.to_sentence) unless vote.save
        render json: { member_mission: @missions.show(@mission.reload), notice: I18n.t("missions.proposals.voted") }
      end

      def unvote
        @mission.votes.where(member: @missions.member).destroy_all
        render json: { member_mission: @missions.show(@mission.reload), notice: I18n.t("missions.proposals.unvoted") }
      end

      def journey
        parcours = ParcoursDuHero.new(@missions.member, impersonation: impersonation?)
        parcours.inscrire_badges!
        render json: { member_journey: parcours.as_json }
      end

      # Comme la v1 : une intention vide l'efface ; seuls les champs reçus changent.
      def week
        attrs = {}
        if params.key?(:week_intention)
          return render_error("invalid", :unprocessable_content) unless params[:week_intention].nil? || params[:week_intention].is_a?(String)
          text = params[:week_intention].to_s.strip.first(500).presence
          attrs.merge!(week_intention: text, week_intention_on: text && Date.current)
        end
        attrs[:heroes_weekly_email] = ActiveModel::Type::Boolean.new.cast(params[:heroes_weekly_email]) == true if params.key?(:heroes_weekly_email)
        @missions.member.update!(attrs) if attrs.any?
        render json: { member_journey: ParcoursDuHero.new(@missions.member.reload).as_json, notice: I18n.t("missions.together.week_saved") }
      end

      def proposal_form
        render json: { member_mission_proposal: ecrire.formulaire_idee }
      end

      def propose
        attrs = params.permit(*Mission::PROPOSAL_ATTRIBUTES).to_h
        return render_error("invalid", :unprocessable_content) unless attrs.values.all? { _1.nil? || _1.is_a?(String) }

        mission = ecrire.proposer(attrs, hub_id: params[:hub_id])
        if mission.errors.any?
          champ = mission.errors.attribute_names.first
          return render_error("invalid", :unprocessable_content, field: champ.to_s, message: mission.errors.full_messages.uniq.to_sentence)
        end
        render json: { id: mission.id, lien: "/app/member/missions/#{mission.id}", notice: I18n.t("missions.proposals.created") }, status: :created
      end

      def positioning
        render json: { member_positioning: ecrire.positionnement(lecture_seule: impersonation?) }
      end

      # Comme la v1 : tous les champs du questionnaire sont repris de ce qui est
      # reçu (un champ absent s'efface) ; au-delà de trois chantiers, 422 et rien
      # n'est écrit. `hero_alerts` ne change que s'il est envoyé.
      def update_positioning
        champs = params.permit(:path, :time, :duration, *HeroProfile::TEXTS, chantiers: []).to_h
        unless champs.except("chantiers").values.all? { _1.nil? || _1.is_a?(String) }
          return render_error("invalid", :unprocessable_content)
        end
        alertes = params.key?(:hero_alerts) ? ActiveModel::Type::Boolean.new.cast(params[:hero_alerts]) == true : nil
        unless ecrire.positionner!(champs.with_indifferent_access, hero_alerts: alertes)
          return render_error("too_many_chantiers", :unprocessable_content, field: "chantiers",
                              message: I18n.t("missions.positioning.too_many", max: HeroProfile::MAX_CHANTIERS))
        end
        render json: { member_positioning: EcrireAuxMissions.new(@missions.member.reload).positionnement,
                       notice: I18n.t("missions.positioning.saved"), lien: "/app/member/missions" }
      end

      private

      def impersonation? = impersonating?
      def ecrire = @ecrire ||= EcrireAuxMissions.new(@missions.member)

      # `MissionProposalsController#set_hub_ids` : sans hub où proposer, 404.
      def require_hubs!
        return if performed?
        render_not_found if ecrire.hub_ids.empty?
      end

      def load_missions
        return if performed?
        member = current_member
        return render_error("no_member", :not_found) unless member
        return render_error("not_a_member", :forbidden) unless impersonation? || member.asbl_member?
        @missions = MissionsMembre.new(member, impersonation: impersonation?)
      end

      def load_mission
        return if performed?
        @mission = @missions.find(params[:id])
        render_not_found unless @mission
      end

      def refuse_impersonation!
        return if performed? || !impersonation?
        render_error("impersonation_refused", :forbidden, message: I18n.t("missions.impersonation_refused"))
      end
    end
  end
end
