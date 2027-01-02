# Where hours can be noted, now that nobody works in « projets » any more
# (Michael, 2027-01-02): a pôle, the life of the collective, the board, or an
# Academy activity. Underneath, a line of hours still lives in a `Project`, the
# technical record that carries the rights and the reporting; the person never
# sees that word. Design projects are not offered: their hours go to Terranova.
class HoursTargets
  GROUPS = %i[poles collective activities].freeze

  # The name shown for the record that carries the hours. The HQ is the
  # collective's own: « Semisto HQ » says nothing to who notes an hour there.
  def self.label(project)
    return if project.nil?

    project.hq? ? I18n.t("hours_targets.collective_life") : project.name
  end

  def initialize(user, hub)
    @user = user
    @hub = hub
  end

  # [{ label:, projects: [{ id:, name: }] }], without the empty groups.
  def groups
    sorted = MyTimesheetsReport.trackable_projects(@user, @hub).reject(&:design?).group_by { |p| group_of(p) }
    GROUPS.filter_map do |key|
      next if sorted[key].blank?

      # The collective life comes first in its group, then the alphabetical order.
      rows = sorted[key].sort_by { |p| [ p.hq? ? 0 : 1, p.name.to_s.downcase ] }
      { label: I18n.t("hours_targets.groups.#{key}"), projects: rows.map { |p| { id: p.id, name: self.class.label(p) } } }
    end
  end

  private

  def group_of(project)
    return :activities if project.academy?

    project.pole_id? && !project.hq? ? :poles : :collective
  end
end
