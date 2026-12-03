module Api
  module V1
    module ParticipantLists
      # v2 : CLÔTURER LE BILAN d'une formation, ou le rouvrir, jumeau de
      # `ParticipantLists::FinanceClosingsController` (v1) sous la garde de
      # l'outil, sans grant de lentille : clôturer = admin du hub ou grant
      # `academio`/`administratio` (`PoleContribution#closable_by?`), rouvrir =
      # admin du hub (`reopenable_by?`). `/academio/activities/{id}/closing` fait
      # le même geste derrière la lentille.
      #
      # C'EST DE L'ARGENT : la clôture fige le partage. `figures` est ce que la
      # personne a lu et confirmé (les `figures` de GET /my/academy/sessions/{id}/finances) ;
      # si le bilan a bougé depuis (une dépense saisie entre-temps), 409
      # `figures_changed` et rien n'est figé. L'index unique de
      # `contribution_closings.project_id` interdit une double clôture : la
      # seconde répond 409 `already_closed`, comme un rouvrir rejoué répond 409
      # `not_closed`.
      class FinanceClosingsController < TrainingToolController
        before_action :set_contribution

        def create
          return render_error("not_applicable", :unprocessable_content) unless @contribution.applicable?
          return render_error("already_closed", :conflict) if @contribution.closed?
          return render_error("forbidden", :forbidden) unless @contribution.closable_by?(Current.user, current_hub)

          confirmed = confirmed_figures
          return render_error("figures_required", :unprocessable_content, field: "figures") unless confirmed
          current = AcademySessionFinancesResource.figures(@contribution)
          return render_error("figures_changed", :conflict, figures: current) unless confirmed == current

          @contribution.close!(by: Current.user)
          render json: { closed: true }, status: :created
        rescue PoleContribution::AlreadyClosed
          render_error("already_closed", :conflict)
        rescue PoleContribution::NotApplicable
          render_error("not_applicable", :unprocessable_content)
        end

        def destroy
          return render_error("not_closed", :conflict) unless @contribution.closed?
          return render_error("forbidden", :forbidden) unless @contribution.reopenable_by?(Current.user, current_hub)

          @contribution.reopen!
          render json: { closed: false }
        end

        private

        def set_contribution
          list = find_list!(params[:participant_list_id], academy_only: true)
          @contribution = ::Academio::ActivityFinancialReport.for(list.bucket).contribution
        end

        # `figures` : un objet de montants entiers en centimes, rien d'autre.
        def confirmed_figures
          raw = params[:figures]
          return nil unless raw.respond_to?(:to_unsafe_h)

          h = raw.to_unsafe_h
          return nil if h.empty? || !h.values.all? { |v| v.is_a?(Integer) || v.to_s.match?(/\A-?\d+\z/) }

          h.to_h { |k, v| [ k.to_s, v.to_i ] }
        end
      end
    end
  end
end
