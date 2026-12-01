module Api
  module V1
    module Administratio
      # Les EXERCICES des structures du hub (audit comptable 2026-10-20, priorité
      # 2) — mêmes gestes que l'écran « Exercices » : la liste (créée à la demande,
      # années civiles), le bilan d'un exercice avec ses contrôles avant clôture,
      # la clôture et la réouverture (admins du hub, motif exigé pour rouvrir).
      class FiscalYearsController < BaseController
        before_action :set_fiscal_year, only: %i[show update close reopen comptes]
        before_action :require_api_admin!, only: %i[update close reopen]

        # GET /administratio/fiscal-years[?structure_id=]
        def index
          structures = current_hub.structures.ordered
          structures = structures.where(id: params[:structure_id]) if params[:structure_id].present?
          years = structures.flat_map { |structure| FiscalYear.ensure_for(structure).reverse }
          render json: { fiscal_years: years.map { |year| summary(year) } }
        end

        # GET /administratio/fiscal-years/:id — le bilan (figé si clôturé) et, pour
        # un exercice ouvert, les contrôles avant clôture.
        def show
          render json: { fiscal_year: detail(@fiscal_year) }
        end

        # PATCH /administratio/fiscal-years/:id — l'annexe (priorité 3) : règles
        # d'évaluation, droits et engagements, informations, et les postes du
        # patrimoine que les pièces ne savent pas (`patrimoine`, en cents ou en
        # euros « 1.234,56 »). Refusé une fois l'exercice clôturé.
        #
        # Priorité 4 — et, une fois l'exercice clôturé, son approbation :
        # `approved_by_assembly_id` (null retire l'approbation), `discharge_granted`,
        # `filed_on` (dépôt au greffe).
        APPROVAL_KEYS = %w[approved_by_assembly_id discharge_granted filed_on].freeze

        def update
          approval = params.permit(*APPROVAL_KEYS).to_h
          annex = params.permit(*::FiscalYear::ANNEX_TEXTS, patrimoine: ::FiscalYear::MANUAL_PATRIMOINE).to_h
          if annex.any?
            return render_error("closed", :unprocessable_content) if @fiscal_year.closed?
            @fiscal_year.update_annex!(annex)
          end
          if approval.any?
            return render_error("not_closed", :unprocessable_content) unless @fiscal_year.closed?
            @fiscal_year.record_approval!(approval.transform_values(&:presence).merge(approval.slice("discharge_granted")))
          end
          render json: { fiscal_year: detail(@fiscal_year) }
        end

        # GET /administratio/fiscal-years/:id/accounts — les comptes annuels en PDF
        # (« Projet » sur chaque page tant que l'exercice est ouvert).
        def comptes
          pdf = FiscalYearAccountsPdf.new(@fiscal_year)
          send_data pdf.render, filename: pdf.filename, type: "application/pdf", disposition: "attachment"
        end

        # POST /administratio/fiscal-years/:id/close
        def close
          return render_error("already_closed", :unprocessable_content) if @fiscal_year.closed?
          report = @fiscal_year.report
          unless report.closable?
            return render_error("not_closable", :unprocessable_content, blocking: report.blocking_checks.map { |c| check_json(c) })
          end
          @fiscal_year.close!(by: Current.user)
          render json: { fiscal_year: detail(@fiscal_year) }
        end

        # POST /administratio/fiscal-years/:id/reopen — `reason` obligatoire.
        def reopen
          return render_error("not_closed", :unprocessable_content) unless @fiscal_year.closed?
          @fiscal_year.reopen!(by: Current.user, reason: params[:reason])
          render json: { fiscal_year: detail(@fiscal_year) }
        end

        private

        def set_fiscal_year = @fiscal_year = current_hub.fiscal_years.find(params[:id])

        def summary(year)
          figures = year.closed? ? year.closing : year.report.then { |r| { "revenues_cents" => r.revenues_cents, "expenses_cents" => r.expenses_cents, "result_cents" => r.result_cents } }
          {
            id: year.id, structure_id: year.structure_id, label: year.label,
            starts_on: year.starts_on, ends_on: year.ends_on, status: year.status, over: year.over?,
            closed_at: year.closed_at, closed_by_id: year.closed_by_id,
            approval_stage: year.approval_stage, approval_late: year.approval_late?, approval_due_on: year.approval_due_on,
            approved_by_assembly_id: year.approved_by_assembly_id, discharge_granted: year.discharge_granted, filed_on: year.filed_on,
            revenues_cents: figures["revenues_cents"], expenses_cents: figures["expenses_cents"], result_cents: figures["result_cents"]
          }
        end

        def detail(year)
          report = year.report
          summary(year).merge(
            bilan: year.closed? ? year.closing : report.to_snapshot,
            checks: year.closed? ? [] : report.checks.map { |c| check_json(c) },
            closable: year.open? && report.closable?,
            legal: year.legal,
            annex: year.annex.to_h
          )
        end

        def check_json(check)
          { key: check.key, level: check.level, count: check.count,
            items: check.items.map { |item| { type: item.class.name, id: item.id } } }
        end
      end
    end
  end
end
