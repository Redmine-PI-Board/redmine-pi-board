# frozen_string_literal: true

# Stands in for the tags plugin in the tests: the permission is registered if the plugin does not do it, and
# the tags are read from a hash, so the tests also pass with the real plugin installed.
module PiBoardTagsSupport
  def register_tag_permission
    return if Redmine::AccessControl.permission(PiBoardTags::PERMISSION)

    Redmine::AccessControl.map { |map| map.permission PiBoardTags::PERMISSION, {}, read: true }
  end

  # tags: { issue number => [names] }. Yields the list of the reads, one entry per read.
  def with_tags(tags, present: true)
    register_tag_permission
    reads = []
    PiBoardTags.present = present
    PiBoardTags.reader = lambda do |ids|
      reads << ids
      tags.slice(*ids)
    end
    yield reads
  ensure
    PiBoardTags.present = nil
    PiBoardTags.reader = nil
  end
end
