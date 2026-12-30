module Api
  module V1
    # v2 : la page « TVA » d'Administratif (A13, le trimestre), pour l'écran React
    # `/app/administration/vat`, jumelle de `Administratio::TvaController#show` et
    # de `Administratio::TvaPiecesController#champ`.
    #
    #   GET   /my/administratif/tva?structure_id=&exercice=&trimestre=&onglet=&a_corriger=1
    #   GET   /my/administratif/tva/listing?structure_id=&annee=   (le listing annuel des clients)
    #   PATCH /my/administratif/tva/pieces/:sorte/:id   { champ, valeur }  (sorte : depense | recette)
    #
    # LA GARDE EST CELLE DE LA v1 : le scope `administratio`, croisé avec le grant
    # du hub (`require_scope!`), et rien hors du hub courant (une structure ou une
    # pièce d'un autre hub ne sélectionne rien). Corriger une pièce n'est pas
    # réservé aux admins, comme en v1 ; inscrire le dépôt l'est (`gestes.deposer`).
    #
    # Les filtres de la barre v1 passent dans l'URL : `structure_id` (la
    # déclaration est par structure, la structure par défaut du hub sinon),
    # `exercice` (une année, ou `tous`), puis `trimestre` (« 2026-T3 ») parmi les
    # trimestres de l'exercice ; un trimestre demandé emmène son exercice avec lui.
    class MyAdministratifTvaController < Administratio::BaseController
      include ::Administratio::EditionEnLigne
      include ::Administratio::TvaPiecesEcriture

      TOUS = "tous".freeze
      SORTES = { "depense" => "expense", "recette" => "revenue" }.freeze

      before_action :set_filtres

      # La page, et la coquille d'Administratif (barre, structures, exercices) de
      # l'écran React.
      def show
        cadre = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: @structure, annee: @filtres[:exercice]).cadre
        render json: { tva: resource.serialize.merge(cadre) }
      end

      # Le listing annuel des clients assujettis (v1 `tva#listing`), pour l'écran React
      # `/app/administration/vat/listing` : `annee` (défaut : l'année écoulée, celle qu'on
      # dépose avant le 31 mars) et la structure. Le fichier XML est celui de
      # `/administratio/vat/listing/xml`. Lecture seule, comme la v1.
      def listing
        annee = params[:annee].to_i
        annee = ::ClientListing.default_year unless annee.between?(2000, 2100)
        cadre = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: @structure, annee: annee).cadre
        vue = ::Administratio::ListingVue.new(hub: current_hub, structure: @structure, annee: annee)
        render json: { tva_listing: cadre.merge(vue.as_json) }
      end

      # Un champ d'une pièce du trimestre : la liste blanche de la v1, écrite par
      # `update!` (validations, journal, verrou d'exercice clôturé). La réponse
      # rend la pièce et la page recalculée (synthèse, grilles, onglets).
      def piece
        kind = SORTES[params[:sorte].to_s] or return render_error("not_found", :not_found)
        @piece = (kind == "expense" ? current_hub.expenses : current_hub.revenues).find(params[:id])
        champ = params[:champ].to_s
        unless CHAMPS.fetch(kind).include?(champ)
          return render_error("champ_refuse", :unprocessable_content, message: I18n.t("administratif.tva.erreurs.champ_refuse"))
        end

        appliquer_en_ligne(@piece, champ, params[:valeur])
        @piece.reload
        @vat = nil
        render json: { piece: resource.piece(@piece), tva: resource.serialize, message: I18n.t("administratif.tva.enregistre") }
      rescue ActiveRecord::RecordInvalid => e
        # Le verrou d'exercice a son code, comme le reste de l'API Administratio
        # (`render_invalid` de la base) ; le reste est une saisie refusée.
        verrou = (e.record.errors.details[:base].map { |d| d[:error] } & VERROUS_EXERCICE).any?
        render_error(verrou ? "fiscal_year_closed" : "invalid", :unprocessable_content,
                     champ: champ, message: message_en_ligne(e.record, champ), messages: e.record.errors.full_messages)
      end

      private

      # `Administratio::EditionEnLigne` traduit avec `t`, que `ActionController::API` n'a pas.
      def t(cle, **opts) = I18n.t(cle, **opts)
      def piece_en_ligne = @piece

      def resource
        AdministratifTvaResource.new(vat: vat_return, filtres: @filtres, onglet: onglet, a_corriger: params[:a_corriger].to_s == "1",
                                     admin: Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? == true,
                                     colonnes: colonnes)
      end

      # Les colonnes du tableau des pièces, choisies par la personne (le menu
      # « Colonnes » écrit par `PATCH /my/administratif/colonnes/:table`).
      def colonnes
        table = onglet == "depenses" ? "tva_depenses" : "tva_recettes"
        ::Administratio::DepensesVue.colonnes_json(::Administratio::TableColumns.for(Current.user, table), table)
      end

      def vat_return = @vat ||= VatReturn.new(current_hub, @quarter, structure: @structure)
      def onglet = AdministratifTvaResource::ONGLETS.include?(params[:onglet]) ? params[:onglet] : "depenses"

      # Les filtres, comme `Administratio::TvaController#set_vat_return` et
      # `Administratio::Exercice`, l'exercice lu dans l'URL plutôt qu'en session.
      def set_filtres
        structures = current_hub.structures.ordered.to_a
        @structure = structures.find { |s| s.id.to_s == params[:structure_id].to_s } || Structure.default_for(current_hub)
        demande = VatReturn::Quarter.from_key(params[:trimestre])
        annee = exercice_demande
        annee = demande.year if demande && annee && annee != demande.year
        periode = annee && periode_de(annee)
        tous = VatReturn.quarters_for(current_hub)
        tous |= [ demande ] if demande
        trimestres = tous.select { |q| periode.nil? || periode.cover?(q.range.first) }
        @quarter = demande || [ VatReturn.default_quarter ].find { |q| trimestres.include?(q) } || trimestres.first || VatReturn.default_quarter
        @filtres = { structures: structures, exercice: annee, exercices: exercices(annee), trimestres: trimestres }
      end

      # Sans choix : l'exercice en cours (l'année civile), comme la barre v1.
      def exercice_demande
        valeur = params[:exercice].to_s
        return nil if valeur == TOUS
        a = valeur.to_i
        a.between?(2000, 2100) ? a : Date.current.year
      end

      # L'exercice de la structure qui commence cette année-là, sinon l'année civile.
      def periode_de(annee)
        propre = @structure && current_hub.fiscal_years.where(structure_id: @structure.id).where("EXTRACT(YEAR FROM starts_on) = ?", annee).first
        propre ? propre.range : Date.new(annee).all_year
      end

      # Les années du sélecteur (de la première pièce à l'année en cours) et
      # celles que tous les exercices de la structure ont clôturées.
      def exercices(annee)
        hub = current_hub
        premieres = [
          hub.fiscal_years.minimum(:starts_on),
          hub.expenses.minimum(Arel.sql("COALESCE(invoice_date, created_at::date)")),
          hub.revenues.minimum(Arel.sql("COALESCE(date, created_at::date)")),
          hub.transactions.minimum(:date)
        ].compact.map(&:year)
        fin = [ Date.current.year, hub.fiscal_years.maximum(:starts_on)&.year, annee ].compact.max
        debut = [ premieres.min || fin, annee || fin ].min
        scope = hub.fiscal_years
        scope = scope.where(structure_id: @structure.id) if @structure
        statuts = scope.pluck(Arel.sql("EXTRACT(YEAR FROM starts_on)::int"), :status).group_by(&:first)
                       .transform_values { |l| l.all? { |_, s| s == "closed" } }
        (debut..fin).to_a.reverse.map { |a| { annee: a, cloture: statuts[a] == true } }
      end
    end
  end
end
