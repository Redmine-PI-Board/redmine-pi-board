# frozen_string_literal: true

# The values of the board's custom fields on issues (from
# PiBoardContext). Redmine's custom_field_value builds an issue's whole list of
# field values first, which for every card of a large board was the biggest part
# of building the grid: the values of the board's own fields are loaded
# for many issues in one query, without a record per value, and read directly.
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
  # or nil. Values preloaded for the board, or an issue loaded with its custom
  # values, are read directly; a new issue, or one whose values were changed in
  # memory, goes through Redmine.
  def value(issue, field)
    return unless field
    return Array(issue.custom_field_value(field)).first if changed_in_memory?(issue)
    return @values[issue.id][field.id]&.first if preloaded?(issue, field)
    return Array(issue.custom_field_value(field)).first unless issue.association(:custom_values).loaded?

    issue.custom_values.find { |value| value.custom_field_id == field.id }&.value
  end

  # The value, or nil if it is blank.
  def present(issue, field)
    value(issue, field)&.presence
  end

  private

  # A new issue, or one whose values Redmine has built in memory (and may have
  # been changed there).
  def changed_in_memory?(issue)
    issue.new_record? || issue.instance_variable_get(:@custom_field_values)
  end

  def preloaded?(issue, field)
    @values&.key?(issue.id) && @preloaded_field_ids.include?(field.id)
  end
end
