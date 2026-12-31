module Api
  module V1
    # v2 : la page « TVA » d'Administratif (A13, le trimestre), pour l'écran React
    # `/app/administration/vat`, jumelle de `Administratio::VatController#show` et
    # de `Administratio::VatRecordsController#champ`.
    #
    #   GET   /my/administration/vat?structure_id=&fiscal_year=&quarter=&tab=&to_fix=1
    #   GET   /my/administration/vat/listing?structure_id=&year=   (le listing annuel des clients)
    #   PATCH /my/administration/vat/records/:sorte/:id   { champ, valeur }  (sorte : expense | revenue)
    #
    # LA GARDE EST CELLE DE LA v1 : le scope `administratio`, croisé avec le grant
    # du hub (`require_scope!`), et rien hors du hub courant (une structure ou une
    # pièce d'un autre hub ne sélectionne rien). Corriger une pièce n'est pas
    # réservé aux admins, comme en v1 ; inscrire le dépôt l'est (`gestures.deposer`).
    #
    # Les filtres de la barre v1 passent dans l'URL : `structure_id` (la
    # déclaration est par structure, la structure par défaut du hub sinon),
    # `fiscal_year` (une année, ou `all`), puis `quarter` (« 2026-T3 ») parmi les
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
        frame = ::Administratio::HomeView.new(hub: current_hub, user: Current.user, structure: @structure, year: @filters[:fiscal_year]).framed
        render json: { vat: resource.serialize.merge(frame) }
      end

      # Le listing annuel des clients assujettis (v1 `vat#listing`), pour l'écran React
      # `/app/administration/vat/listing` : `year` (défaut : l'année écoulée, celle qu'on
      # dépose avant le 31 mars) et la structure. Le fichier XML est celui de
      # `/administratio/vat/listing/xml`. Lecture seule, comme la v1.
      def listing
        year = params[:year].to_i
        year = ::ClientListing.default_year unless year.between?(2000, 2100)
        frame = ::Administratio::HomeView.new(hub: current_hub, user: Current.user, structure: @structure, year: year).framed
        view = ::Administratio::ListingView.new(hub: current_hub, structure: @structure, year: year)
        render json: { vat_listing: frame.merge(view.as_json) }
      end

      # Un champ d'une pièce du trimestre : la liste blanche de la v1, écrite par
      # `update!` (validations, journal, verrou d'exercice clôturé). La réponse
      # rend la pièce et la page recalculée (synthèse, grilles, onglets).
      def record
        kind = params[:kind].to_s.presence_in(SORT_KINDS) or return render_error("not_found", :not_found)
        @record = (kind == "expense" ? current_hub.expenses : current_hub.revenues).find(params[:id])
        field = params[:field].to_s
        unless FIELDS.fetch(kind).include?(field)
          return render_error("champ_refuse", :unprocessable_content, message: I18n.t("administratif.tva.erreurs.champ_refuse"))
        end

        apply_online(@record, field, params[:value])
        @record.reload
        @vat = nil
        render json: { record: resource.record(@record), vat: resource.serialize, message: I18n.t("administratif.tva.enregistre") }
      rescue ActiveRecord::RecordInvalid => e
        # Le verrou d'exercice a son code, comme le reste de l'API Administratio
        # (`render_invalid` de la base) ; le reste est une saisie refusée.
        lock = (e.record.errors.details[:base].map { |d| d[:error] } & FISCAL_YEAR_LOCKS).any?
        render_error(lock ? "fiscal_year_closed" : "invalid", :unprocessable_content,
                     field: field, message: online_message(e.record, field), messages: e.record.errors.full_messages)
      end

      private

      # `Administratio::InlineEditing` traduit avec `t`, que `ActionController::API` n'a pas.
      def t(key, **opts) = I18n.t(key, **opts)
      def inline_record = @record

      def resource
        AdministrationVatResource.new(vat: vat_return, filters: @filters, tab: tab, to_fix: params[:to_fix].to_s == "1",
                                     admin: Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? == true,
                                     columns: columns)
      end

      # Les colonnes du tableau des pièces, choisies par la personne (le menu
      # « Colonnes » écrit par `PATCH /my/administration/columns/:table`).
      def columns
        table = tab == "expenses" ? "tva_depenses" : "tva_recettes"
        ::Administratio::ExpensesView.columns_json(::Administratio::TableColumns.for(Current.user, table), table)
      end

      def vat_return = @vat ||= VatReturn.new(current_hub, @quarter, structure: @structure)
      def tab = AdministrationVatResource::TABS.include?(params[:tab]) ? params[:tab] : "expenses"

      # Les filtres, comme `Administratio::VatController#set_vat_return` et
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
        @filters = { structures: structures, fiscal_year: year, fiscal_years: fiscal_years(year), quarters: quarters }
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
      def fiscal_years(year)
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
        (start..finish).to_a.reverse.map { |a| { year: a, closing: statuses[a] == true } }
      end
    end
  end
end
