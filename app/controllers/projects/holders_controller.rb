module Projects
  # 7b.4-V1.x T4 (ISC-518, D8) — désigner le porteur d'un projet design, depuis la
  # page de l'outil « Conception ». Le porteur est un Contact du CRM : on le
  # choisit, on ne le crée pas ici (Contacto est la seule porte d'entrée d'une
  # personne).
  #
  # Epic #1014 — déplacé de `Conceptio::HoldersController` : garde par
  # appartenance au projet (ISC-844).
  class HoldersController < DesignBaseController
    LIMIT = 20
    MIN_QUERY = 2

    # #1174 — les contacts qu'on peut encore désigner, pour le typeahead. Même
    # porte que la page (`DesignBaseController`) : hors du projet, on tombe en 404
    # avant d'arriver ici — le CRM du hub ne sort jamais d'une porte plus large que
    # l'écran qui l'affiche.
    def candidates
      query = params[:q].to_s.strip
      contacts = if query.length >= MIN_QUERY
        candidate_scope.search_query(query).sorted_by_poster_name.limit(LIMIT)
      else
        Contact.none
      end
      render json: { contacts: contacts.map { |c| { id: c.id, label: c.display_name.to_s, kind: c.kind } } }
    end

    def create
      return unless ensure_editor!(@design.id)

      contact = current_hub.contacts.find(params[:contact_id])
      holder = ProjectHolder.new(project: @design, contact: contact,
                                 primary: @design.project_holders.none?,
                                 position: @design.project_holders.count)
      notice = holder.save ? nil : t("conceptio.holders.already_there")

      redirect_to project_conception_path(@design), notice: notice, status: :see_other
    end

    def destroy
      return unless ensure_editor!(@design.id)

      @design.project_holders.find(params[:id]).destroy!
      redirect_to project_conception_path(@design), status: :see_other
    end

    private

    # Le CRM du hub, moins ceux déjà porteurs de CE projet.
    def candidate_scope
      current_hub.contacts.where.not(id: @design.project_holders.select(:contact_id))
    end
  end
end
