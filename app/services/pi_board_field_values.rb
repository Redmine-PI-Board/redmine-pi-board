# frozen_string_literal: true

# The values of the board's custom fields on issues (from
# PiBoardContext). Redmine's custom_field_value builds an issue's whole list of
# field values first, which for every card of a large board was the biggest part
# of building the grid: the values of the board's own fields are loaded
# for many issues in one query, without a record per value, and read directly.
#
# Redmine can show a field to some roles only, and one of people to administrators only. Whoever may not see it gets
# the board as if the field were empty: nobody learns from the board what Redmine hides.
class PiBoardFieldValues
  # fields: the board's own custom fields, asked for when values are first preloaded.
  def initialize(&fields)
    @fields = fields
  end

  # Loads the values of the board's own custom fields for many issues at once. Those loaded
  # before are loaded again: they may have changed since.
  def preload(issues)
    @preloaded_field_ids ||= @fields.call.compact.map(&:id)
    @values ||= {}
    ids = issues.map(&:id)
    return if ids.empty?

    ids.each { |id| @values[id] = {} }
    CustomValue.where(customized_type: 'Issue', customized_id: ids, custom_field_id: @preloaded_field_ids)
               .order(:id).pluck(:customized_id, :custom_field_id, :value)
               .each { |issue_id, field_id, value| (@values[issue_id][field_id] ||= []) << value }
  end

  # The value of a custom field of an issue (the first one of a multiple field),
  # or nil, also when the user may not see it. Values preloaded for the board, or
  # an issue loaded with its custom values, are read directly; a new issue, or one
  # whose values were changed in memory, goes through Redmine.
  def value(issue, field)
    return unless field && (for_all?(field) || shown?(field, issue.project))
    return Array(issue.custom_field_value(field)).first if changed_in_memory?(issue)
    return @values[issue.id][field.id]&.first if preloaded?(issue, field)
    return Array(issue.custom_field_value(field)).first unless issue.association(:custom_values).loaded?

    issue.custom_values.find { |value| value.custom_field_id == field.id }&.value
  end

  # The value, or nil if it is blank.
  def present(issue, field)
    value(issue, field)&.presence
  end

  # The issues with these values ({ field id => value }), as far as the user may see the fields.
  def matching(issues, wanted)
    fields = @fields.call.compact.index_by { |field| field.id.to_s }
    wanted.reduce(issues) do |found, (id, value)|
      found = found.where(project_id: projects_showing(fields[id], issues)) unless fields[id].visible?
      found.where(id: CustomValue.where(customized_type: 'Issue', custom_field_id: id, value: value).select(:customized_id))
    end
  end

  # Whether the user may see a field on the issues or versions of a project (a field of people: anywhere); Redmine is
  # asked once for each.
  def shown?(field, project)
    @shown ||= {}
    @shown.fetch([field.id, project.id]) { |key| @shown[key] = field.visible_by?(project) }
  end

  private

  # Whether everybody sees the field. Kept, as asking the record for every value of a large board takes milliseconds.
  def for_all?(field)
    @for_all ||= {}.compare_by_identity
    @for_all.fetch(field) { @for_all[field] = field.visible? }
  end

  def projects_showing(field, issues)
    Project.where(id: issues.reorder(nil).select(:project_id)).select { |project| shown?(field, project) }
  end

  # A new issue, or one whose values Redmine has built in memory (and may have
  # been changed there).
  def changed_in_memory?(issue)
    issue.new_record? || issue.instance_variable_get(:@custom_field_values)
  end

  def preloaded?(issue, field)
    @values&.key?(issue.id) && @preloaded_field_ids.include?(field.id)
  end
end
