module Planto
  # Phase 7 — mécanique commune des trois TABLEURS Planto (genres / espèces /
  # variétés) : édition inline d'une cellule (Turbo Frame), édition en lot d'une
  # colonne (batch), coercition par type de colonne et journalisation Event
  # (traçabilité globale, sans hub). Chaque contrôleur fournit `base_scope`,
  # `grid_columns`, `find_record`, `resource_key` et les helpers de chemin
  # (`grid_*_path`). La LECTURE reste ouverte ; `update`/`batch` sont grant-gatés.
  module Griddable
    extend ActiveSupport::Concern

    PER_PAGE = 50

    included do
      # ÉCRITURES grant-gatées. NB : ne PAS re-déclarer ce `before_action` dans
      # un contrôleur incluant Griddable — redéclarer le même symbole écrase le
      # `only:` d'origine (les writes ne seraient plus gardés). On gate ici, une
      # fois, la liste complète : new/create s'ajoutent aux cell/update/batch.
      before_action :require_planto_grant!, only: %i[new create cell update batch]
      helper_method :grid_columns, :resource_key, :safe_filter_params
    end

    # Formulaire d'édition inline d'UNE cellule (remplace le Turbo Frame en place).
    def cell
      @record = find_record
      @column = column_for(params[:field])
      return head :not_found unless @column
      # Le lien « annuler » repasse la cellule en lecture (mode=read) ; sinon on
      # sert le formulaire d'édition inline.
      if params[:mode] == "read"
        render partial: "planto/grid/cell", locals: { record: @record, column: @column, editable: true }
      else
        render "planto/grid/cell_form"
      end
    end

    # Sauvegarde d'une cellule → re-rend le Turbo Frame en mode lecture.
    def update
      @record = find_record
      @column = column_for(params[:field])
      return head :not_found unless @column

      if @record.update(@column[:key] => coerce(@column, cell_param))
        log_edit!(@record, @column[:key])
        render partial: "planto/grid/cell", locals: { record: @record, column: @column, editable: true }
      else
        @error = @record.errors.full_messages.to_sentence
        render "planto/grid/cell_form", status: :unprocessable_content
      end
    end

    # Édition en lot : applique une valeur à UNE colonne sur les lignes cochées.
    def batch
      column = column_for(params[:field])
      ids = Array(params[:ids]).reject(&:blank?)
      done = 0
      if column && ids.any?
        value = coerce(column, cell_param)
        base_scope.where(id: ids).find_each do |rec|
          done += 1 if rec.update(column[:key] => value).tap { |ok| log_edit!(rec, column[:key]) if ok }
        end
        flash[:notice] = t("planto.grid.batch_done", count: done)
      end
      redirect_to grid_index_path(safe_filter_params)
    end

    private

    def column_for(field)
      grid_columns.find { |c| c[:key].to_s == field.to_s }
    end

    def cell_param
      params.dig(:value) || params.dig(resource_key, params[:field].to_s)
    end

    # Coercition par type de colonne (blank → nil pour les nombres/notes).
    def coerce(column, raw)
      case column[:type]
      when :boolean then ActiveModel::Type::Boolean.new.cast(raw)
      when :rating, :number then raw.presence
      else raw.to_s
      end
    end

    # Journal d'activité GLOBAL (sans hub) — traçabilité des modifications de fiche.
    def log_edit!(record, field)
      Event.create!(actor: Current.user, target: record, action: "planto.updated",
                    details: { field: field.to_s })
    end

    # Pagination + total pour le rendu de la grille (appelé depuis les `index`).
    def paginate(scope)
      # Un scope groupé (ex. genres avec COUNT d'espèces) renvoie un Hash sur
      # `count` : le total = nombre de groupes. Sinon count classique.
      raw = scope.group_values.present? ? scope.unscope(:select).count : scope.count
      @total = raw.is_a?(Hash) ? raw.size : raw
      @page  = [ params[:page].to_i, 1 ].max
      @pages = [ (@total.to_f / PER_PAGE).ceil, 1 ].max
      scope.limit(PER_PAGE).offset((@page - 1) * PER_PAGE)
    end

    # Query params conservés au fil des filtres/tri/pagination (jamais les jetons
    # d'action batch).
    def safe_filter_params
      params.slice(:q, :genus_id, :species_id, :plant_type, :strate, :edible, :taste,
                   :foliage_type, :unknown, :sort, :dir, :page).to_unsafe_h.reject { |_, v| v.blank? }
    end
  end
end
