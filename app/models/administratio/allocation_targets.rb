# What an expense or a revenue is split on (« Ventiler sur »): an Academy
# activity or a design project, nothing else. What belongs to neither stays on
# the piece's pôle.
#
# Design projects live in Semisto Terranova: their list is the one of the maps
# of the hub's team. The amounts stay here, on a `Project` of kind design that
# carries the number of its map (`projects.terranova_map_id`). That record is
# found by its map, else by the address pasted on it or by its name, and is only
# born (archived: nobody works in it) when a piece is saved on a map that has none.
#
# A choice is a key: « 12 » for a project, « map:12 » for a map without one yet.
class Administratio::AllocationTargets
  MAP_KEY = /\Amap:(\d+)\z/
  CACHE = 10.minutes
  # A finished activity is still offered first while its invoices come in.
  RECENT = 3.months

  def initialize(hub:, user:)
    @hub = hub
    @user = user
  end

  def as_json(*)
    now, past = activities.partition { |p| p.status == "active" && !p.academy_cancelled? && recent?(p) }
    {
      from_terranova: !maps.nil?,
      groups: [
        group("academy", now.sort_by { |p| [ p.academy_first_day || Date.new(9999), sort_key(p.name) ] }.map { |p| activity_json(p) }),
        group("design", design.sort_by { |o| sort_key(o[:label]) }),
        group("past_activities", past.sort_by { |p| [ -(p.academy_first_day&.jd || 0), sort_key(p.name) ] }.map { |p| activity_json(p) }),
        group("former_projects", former.sort_by { |p| sort_key(p.name) }.map { |p| { key: p.id.to_s, label: p.name } })
      ]
    }
  end

  # The project a key stands for, nil for a blank one. A map without a project
  # gives a new one, NOT saved: it is with the piece that is put on it, or not at all.
  def project(key)
    return if key.blank?
    return @hub.projects.find(key) unless (map_id = key.to_s[MAP_KEY, 1]&.to_i)

    @picked ||= {}
    @picked[map_id] ||= project_of(map!(map_id)) || new_project(map!(map_id))
  end

  # `allocations_attributes` as the screen sends them, each choice turned into its project.
  def resolve!(attributes)
    rows = attributes.is_a?(Hash) ? attributes.values : Array(attributes)
    rows.each do |row|
      next unless row["project_id"].to_s.match?(MAP_KEY)

      row["project"] = project(row.delete("project_id"))
    end
    attributes
  end

  # Says by hand which project a map is, when its name does not.
  def link!(map_id, project)
    map = map!(map_id)
    Project.transaction do
      @hub.projects.where(terranova_map_id: map["id"]).where.not(id: project.id).update_all(terranova_map_id: nil)
      project.update!(terranova_map_id: map["id"])
    end
  end

  private

  def group(key, options) = { key: key, label: I18n.t("administratio.allocation_targets.#{key}"), options: options }

  def activity_json(project)
    day = project.academy_first_day
    { key: project.id.to_s, label: project.name, detail: day && I18n.l(day, format: :long) }.compact
  end

  def recent?(project)
    last = project.academy_last_day
    last.nil? || last >= RECENT.ago.to_date
  end

  def activities
    @activities ||= Project.preload_academy_session_bounds(offered.where(kind: "academy").to_a)
  end

  # The ones that carry amounts first: of two projects with the same name (a
  # merged duplicate), the accounts are on that one.
  def design_projects
    @design_projects ||= begin
      used = [ ExpenseAllocation, RevenueAllocation ].flat_map { |split| split.where(project_id: @hub.projects.select(:id)).distinct.pluck(:project_id) }.to_set
      offered.where(kind: "design").sort_by { |p| [ used.include?(p.id) ? 0 : 1, p.status == "active" ? 0 : 1, p.id ] }
    end
  end

  def offered = @hub.projects.where(status: %w[active archived], is_template: false, demo: false)

  # Terranova's list; without it, the projects known to have a map, or the open
  # ones when the hub is not linked to Terranova.
  def design
    return design_kept.map { |p| { key: p.id.to_s, label: p.name } } if maps.nil?

    maps.map do |map|
      project = project_of(map)
      { key: project ? project.id.to_s : "map:#{map["id"]}", label: map["name"], also: (project.name if project && project.name != map["name"]) }.compact
    end
  end

  def design_kept = design_projects.select { |p| @hub.terranova_link ? p.terranova_map_id : p.status == "active" }

  def former = design_projects - (maps.nil? ? design_kept : maps.filter_map { |map| project_of(map) })

  # One project per map, and one map per project: a sure link first, then a name.
  def project_of(map) = projects_by_map[map["id"]]

  def projects_by_map
    @projects_by_map ||= begin
      free = design_projects.dup
      found = {}
      [
        ->(project, map) { project.terranova_map_id == map["id"] },
        ->(project, map) { project.terranova_map_id.nil? && pasted_maps[project.id]&.include?(map["id"]) },
        ->(project, map) { project.terranova_map_id.nil? && bare_name(project.name) == bare_name(map["name"]) }
      ].each do |same|
        (maps || []).each do |map|
          next if found[map["id"]] || !(project = free.find { |p| same.call(p, map) })

          found[map["id"]] = free.delete(project)
        end
      end
      found
    end
  end

  def pasted_maps
    @pasted_maps ||= Tool.where(kind: "designer_map", project_id: design_projects.map(&:id)).group_by(&:project_id)
                         .transform_values { |tools| tools.filter_map(&:designer_map_id) }
  end

  # « Erpent (Jeanne et Paul) » and « Erpent » are the same place.
  def bare_name(name) = sort_key(name.to_s.gsub(/\([^)]*\)/, "")).gsub(/[^a-z0-9]+/, " ").strip

  def sort_key(text) = I18n.transliterate(text.to_s).downcase

  def map!(map_id) = maps&.find { |map| map["id"] == map_id.to_i } || raise(ActiveRecord::RecordNotFound)

  def new_project(map)
    Project.new(hub: @hub, kind: "design", status: "archived", name: map["name"], terranova_map_id: map["id"], creator: @user)
  end

  # [{id, name}] or nil when Terranova cannot say. Its answer is kept a little,
  # for the whole hub, and the last one serves while it does not answer.
  def maps
    return @maps if defined?(@maps)

    @maps = @hub.terranova_link && (Rails.cache.read(cache_key) || read_maps)
  end

  def read_maps
    list = rooms
    return Rails.cache.read("#{cache_key}/last") unless list

    list = list.map { |room| room.slice("id", "name") }
    Rails.cache.write(cache_key, list, expires_in: CACHE)
    Rails.cache.write("#{cache_key}/last", list, expires_in: 30.days)
    list
  end

  # Terranova only answers to a member of its team: the person who linked the
  # hub, else the one who asks. Only names and numbers of maps are kept of it.
  def rooms
    [ @hub.terranova_link.connected_by, @user ].compact.uniq.each do |member|
      return @hub.terranova_link.discussions.rooms(member.proven_emails).fetch("rooms")
    rescue Terranova::Error
      next
    end
    nil
  end

  def cache_key = "administratio/allocation_targets/#{@hub.id}"
end
