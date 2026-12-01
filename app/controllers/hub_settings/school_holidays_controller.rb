module HubSettings
  # 2026-10-28 (Michael) — les « Congés scolaires » du hub. Ils vivaient dans les
  # Réglages d'Academy (« Jours sans formation ») ; ils regardent tout le
  # collectif et s'affichent sur le calendrier global : ils viennent donc ici,
  # avec les autres réglages d'UN hub (critère de `BaseController`). Admins du hub.
  #
  # Le stockage ne change pas : `TrainingHoliday`, un jour par ligne. L'écran,
  # lui, parle en PÉRIODES (passe UX/CDO 2026-07-14) — on pose début → fin +
  # libellé, on retire une période entière (`TrainingHoliday.create_period!`,
  # `#destroy_period!`, partagés avec l'API).
  class SchoolHolidaysController < BaseController
    def index
      holidays    = current_hub.training_holidays.order(:date).to_a
      # Les périodes se lisent dans l'ordre du calendrier ; la plus proche en tête.
      @periods    = TrainingHoliday.ranges(holidays).reverse
      @days_count = holidays.size
      # date → id : supprimer une période part de l'id de son premier jour.
      @id_by_date = holidays.index_by(&:date).transform_values(&:id)
      @holiday    = current_hub.training_holidays.new
    end

    def create
      starts_on, ends_on, label = period_params
      count = TrainingHoliday.create_period!(hub: current_hub, starts_on: starts_on, ends_on: ends_on, label: label)
      redirect_to hub_settings_school_holidays_path, notice: t("flash.training_holidays.created_period", count: count)
    rescue TrainingHoliday::InvalidPeriod
      redirect_to hub_settings_school_holidays_path, alert: t("school_holidays.invalid_range")
    end

    def destroy
      count = current_hub.training_holidays.find(params[:id]).destroy_period!
      redirect_to hub_settings_school_holidays_path, notice: t("flash.training_holidays.deleted_period", count: count)
    end

    private

    def period_params
      p = params.require(:training_holiday).permit(:starts_on, :ends_on, :label)
      [ p[:starts_on].presence&.to_date, p[:ends_on].presence&.to_date, p[:label].presence ]
    rescue Date::Error
      [ nil, nil, nil ]
    end
  end
end
