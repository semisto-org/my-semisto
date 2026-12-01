module Api
  module V1
    module Projects
      # #1159 — LE PORTEUR D'UN CHANTIER, PAR L'API.
      #
      # Jumeau de `Projects::HoldersController`. Le porteur est un Contact du CRM
      # de CE hub : on le choisit, on ne le crée pas ici (Contacto est la seule
      # porte d'entrée d'une personne) — un `contact_id` d'un autre hub tombe en
      # 404, comme tout ce qu'on n'a pas le droit de voir.
      #
      # GARDE — `ensure_editor!` : désigner un porteur n'est PAS un geste de
      # coordination. C'est un fait du chantier, écrit par ses membres ; un
      # porteur du grant non membre reçoit 403 `coordination_read_only`.
      class HoldersController < DesignBaseController
        def create
          return unless ensure_editor!

          contact = Current.hub.contacts.find(params[:contact_id])
          holder = ProjectHolder.new(project: @design, contact: contact,
                                     primary: @design.project_holders.none?,
                                     position: @design.project_holders.count)
          # Le doublon est nommé plutôt que rendu en « invalid » : un agent qui
          # rejoue son geste doit pouvoir distinguer « déjà là » d'une erreur.
          return render_error("already_there", :unprocessable_content) unless holder.save

          render_design(status: :created)
        end

        def destroy
          return unless ensure_editor!

          @design.project_holders.find(params[:id]).destroy!
          render_design
        end
      end
    end
  end
end
