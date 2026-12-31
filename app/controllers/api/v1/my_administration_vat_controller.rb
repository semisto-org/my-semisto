module Api
  module V1
    # v2 : la page « TVA » d'Administratif (A13, le trimestre), pour l'écran React
    # `/app/administration/vat`, jumelle de `Administratio::TvaController#show` et
    # de `Administratio::VatRecordsController#champ`.
    #
    #   GET   /my/administration/vat?structure_id=&fiscal_year=&quarter=&tab=&to_fix=1
    #   GET   /my/administration/vat/listing?structure_id=&year=   (le listing annuel des clients)
    #   PATCH /my/administration/vat/records/:sorte/:id   { champ, valeur }  (sorte : expense | revenue)
    #
    # LA GARDE EST CELLE DE LA v1 : le scope `administratio`, croisé avec le grant
    # du hub (`require_scope!`), et rien hors du hub courant (une structure ou une
    # pièce d'un autre hub ne sélectionne rien). Corriger une pièce n'est pas
    # réservé aux admins, comme en v1 ; inscrire le dépôt l'est (`gestes.deposer`).
    #
    # Les filtres de la barre v1 passent dans l'URL : `structure_id` (la
    # déclaration est par structure, la structure par défaut du hub sinon),
    # `exercice` (une année, ou `all`), puis `trimestre` (« 2026-T3 ») parmi les
    # trimestres de l'exercice ; un trimestre demandé emmène son exercice avec lui.
    class MyAdministrationVatController < Administratio::BaseController
      include ::Administratio::InlineEditing
      include ::Administratio::VatRecordsWriting

      ALL = "all".freeze
      SORT_KINDS = %w[expense revenue].freeze

      before_action :set_filters

      # La page, et la coquille d'Administratif (barre, structures, exercices) de
      # l'écran React.
      def show
        frame = ::Administratio::HomeView.new(hub: current_hub, user: Current.user, structure: @structure, annee: @filters[:exercice]).cadre
        render json: { tva: resource.serialize.merge(frame) }
      end

      # Le listing annuel des clients assujettis (v1 `tva#listing`), pour l'écran React
      # `/app/administration/vat/listing` : `annee` (défaut : l'année écoulée, celle qu'on
      # dépose avant le 31 mars) et la structure. Le fichier XML est celui de
      # `/administratio/vat/listing/xml`. Lecture seule, comme la v1.
      def listing
        year = params[:year].to_i
        year = ::ClientListing.default_year unless year.between?(2000, 2100)
        frame = ::Administratio::HomeView.new(hub: current_hub, user: Current.user, structure: @structure, annee: year).cadre
        view = ::Administratio::ListingView.new(hub: current_hub, structure: @structure, annee: year)
        render json: { tva_listing: frame.merge(view.as_json) }
      end

      # Un champ d'une pièce du trimestre : la liste blanche de la v1, écrite par
      # `update!` (validations, journal, verrou d'exercice clôturé). La réponse
      # rend la pièce et la page recalculée (synthèse, grilles, onglets).
      def piece
        kind = params[:sorte].to_s.presence_in(SORT_KINDS) or return render_error("not_found", :not_found)
        @piece = (kind == "expense" ? current_hub.expenses : current_hub.revenues).find(params[:id])
        field = params[:champ].to_s
        unless FIELDS.fetch(kind).include?(field)
          return render_error("champ_refuse", :unprocessable_content, message: I18n.t("administratif.tva.erreurs.champ_refuse"))
        end

        apply_online(@piece, field, params[:valeur])
        @piece.reload
        @vat = nil
        render json: { piece: resource.piece(@piece), tva: resource.serialize, message: I18n.t("administratif.tva.enregistre") }
      rescue ActiveRecord::RecordInvalid => e
        # Le verrou d'exercice a son code, comme le reste de l'API Administratio
        # (`render_invalid` de la base) ; le reste est une saisie refusée.
        lock = (e.record.errors.details[:base].map { |d| d[:error] } & FISCAL_YEAR_LOCKS).any?
        render_error(lock ? "fiscal_year_closed" : "invalid", :unprocessable_content,
                     champ: field, message: online_message(e.record, field), messages: e.record.errors.full_messages)
      end

      private

      # `Administratio::InlineEditing` traduit avec `t`, que `ActionController::API` n'a pas.
      def t(key, **opts) = I18n.t(key, **opts)
      def inline_record = @piece

      def resource
        AdministrationVatResource.new(vat: vat_return, filtres: @filters, onglet: onglet, a_corriger: params[:to_fix].to_s == "1",
                                     admin: Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? == true,
                                     colonnes: colonnes)
      end

      # Les colonnes du tableau des pièces, choisies par la personne (le menu
      # « Colonnes » écrit par `PATCH /my/administration/columns/:table`).
      def colonnes
        table = onglet == "expenses" ? "tva_depenses" : "tva_recettes"
        ::Administratio::ExpensesView.columns_json(::Administratio::TableColumns.for(Current.user, table), table)
      end

      def vat_return = @vat ||= VatReturn.new(current_hub, @quarter, structure: @structure)
      def onglet = AdministrationVatResource::TABS.include?(params[:tab]) ? params[:tab] : "expenses"

      # Les filtres, comme `Administratio::TvaController#set_vat_return` et
      # `Administratio::FiscalYearScope`, l'exercice lu dans l'URL plutôt qu'en session.
      def set_filters
        structures = current_hub.structures.ordered.to_a
        @structure = structures.find { |s| s.id.to_s == params[:structure_id].to_s } || Structure.default_for(current_hub)
        request = VatReturn::Quarter.from_key(params[:quarter])
        year = requested_fiscal_year
        year = request.year if request && year && year != request.year
        period = year && period_of(year)
        all = VatReturn.quarters_for(current_hub)
        all |= [ request ] if request
        quarters = all.select { |q| period.nil? || period.cover?(q.range.first) }
        @quarter = request || [ VatReturn.default_quarter ].find { |q| quarters.include?(q) } || quarters.first || VatReturn.default_quarter
        @filters = { structures: structures, exercice: year, exercices: exercices(year), trimestres: quarters }
      end

      # Sans choix : l'exercice en cours (l'année civile), comme la barre v1.
      def requested_fiscal_year
        value = params[:fiscal_year].to_s
        return nil if value == ALL
        a = value.to_i
        a.between?(2000, 2100) ? a : Date.current.year
      end

      # L'exercice de la structure qui commence cette année-là, sinon l'année civile.
      def period_of(year)
        own = @structure && current_hub.fiscal_years.where(structure_id: @structure.id).where("EXTRACT(YEAR FROM starts_on) = ?", year).first
        own ? own.range : Date.new(year).all_year
      end

      # Les années du sélecteur (de la première pièce à l'année en cours) et
      # celles que tous les exercices de la structure ont clôturées.
      def exercices(year)
        hub = current_hub
        first = [
          hub.fiscal_years.minimum(:starts_on),
          hub.expenses.minimum(Arel.sql("COALESCE(invoice_date, created_at::date)")),
          hub.revenues.minimum(Arel.sql("COALESCE(date, created_at::date)")),
          hub.transactions.minimum(:date)
        ].compact.map(&:year)
        finish = [ Date.current.year, hub.fiscal_years.maximum(:starts_on)&.year, year ].compact.max
        start = [ first.min || finish, year || finish ].min
        scope = hub.fiscal_years
        scope = scope.where(structure_id: @structure.id) if @structure
        statuses = scope.pluck(Arel.sql("EXTRACT(YEAR FROM starts_on)::int"), :status).group_by(&:first)
                       .transform_values { |l| l.all? { |_, s| s == "closed" } }
        (start..finish).to_a.reverse.map { |a| { annee: a, cloture: statuses[a] == true } }
      end
    end
  end
end
