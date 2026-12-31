# Nurserio (P.3) — gestion de stock MINIMALE v1 : les LOTS du hub (l'unité vendue).
# CRUD simple + changement de statut. Hub-scopé via le site (batches_scope). La
# validation « date OU étiquette en production » fait foi côté modèle (P.1).
class Nurserio::LotsController < Nurserio::BaseController
  before_action :set_batch, only: %i[edit update status]
  before_action :set_referentials, only: %i[new create edit update]

  def index
    @status = params[:status].presence
    @site_id = params[:site_id].presence
    scope = batches_scope
    scope = scope.where(status: @status) if @status
    scope = scope.where(site_id: @site_id) if @site_id
    @counts = batches_scope.group(:status).count
    @batches = paginate(scope.order(created_at: :desc).includes(:site, :container, :species, :variety))
    @sites = sites_scope.ordered
  end

  def new
    @batch = Nursery::StockBatch.new(status: "available", growth_stage: "young", quantity: 0, available_quantity: 0)
  end

  def create
    @batch = build_batch(batch_params)
    @batch.save!
    redirect_to nurserio_lots_path, notice: t("nurserio.flash.lot_created")
  rescue ActiveRecord::RecordInvalid => e
    @batch = e.record
    render :new, status: :unprocessable_entity
  rescue ActiveRecord::RecordNotFound
    head :not_found
  end

  def edit; end

  def update
    @batch.assign_attributes(batch_params.except(:site_id))
    @batch.site = sites_scope.find(batch_params[:site_id]) if batch_params[:site_id].present?
    @batch.save!
    redirect_to nurserio_lots_path, notice: t("nurserio.flash.lot_updated")
  rescue ActiveRecord::RecordInvalid => e
    @batch = e.record
    render :edit, status: :unprocessable_entity
  rescue ActiveRecord::RecordNotFound
    head :not_found
  end

  # Changement de statut isolé (patron « un bouton, un état »).
  def status
    new_status = params[:status].to_s
    unless Nursery::StockBatch::STATUSES.include?(new_status)
      return redirect_to nurserio_lots_path, alert: t("nurserio.flash.lot_bad_status")
    end
    @batch.update!(status: new_status)
    redirect_to nurserio_lots_path, notice: t("nurserio.flash.lot_updated")
  rescue ActiveRecord::RecordInvalid => e
    redirect_to nurserio_lots_path, alert: e.record.errors.full_messages.to_sentence
  end

  private

  def set_batch
    @batch = batches_scope.find(params[:id])
  end

  def set_referentials
    @sites = sites_scope.ordered
    @containers = containers_scope.ordered
    @species = Plant::Species.order(:latin_name)
    @varieties = Plant::Variety.order(:latin_name)
  end

  # Construit un lot en imposant un site DU HUB (404 si étranger).
  def build_batch(attrs)
    site = sites_scope.find(attrs[:site_id])
    Nursery::StockBatch.new(attrs.except(:site_id).merge(site: site))
  end

  def batch_params
    params.require(:stock_batch).permit(
      :site_id, :species_id, :variety_id, :container_id, :quantity, :available_quantity,
      :reserved_quantity, :status, :growth_stage, :price_euros, :accepts_semos,
      :expected_availability_on, :availability_label, :origin, :sowing_date, :notes
    )
  end
end
