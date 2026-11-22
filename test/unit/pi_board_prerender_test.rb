require_relative '../test_helper'
require_relative '../support/pi_board_backlog_board'

# PB-908: after a change, the views of a board that were open recently are
# rendered ahead, so the boards find their data in the cache.
class PiBoardPrerenderTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include PiBoardBacklogSupport

  def setup
    @caching, @store, @adapter = ProgramBoardsController.perform_caching, ProgramBoardsController.cache_store, ActiveJob::Base.queue_adapter
    ProgramBoardsController.perform_caching = true
    ActiveJob::Base.queue_adapter = :test # Redmine's tests run jobs inline, which has no background
    ProgramBoardsController.cache_store = ActiveSupport::Cache::MemoryStore.new
  end

  def teardown
    ProgramBoardsController.perform_caching = @caching
    ProgramBoardsController.cache_store = @store
    ActiveJob::Base.queue_adapter = @adapter
  end

  def view(board, user: User.find(1), **params)
    User.current = user
    PiBoardView.new(board.project, { pi: PiBoardBacklogBoard::PI }.merge(params))
  end

  def test_a_shown_view_is_remembered_once_per_user_and_parameters
    with_backlog_board do |board|
      PiBoardPrerender.viewed(view(board))
      PiBoardPrerender.viewed(view(board))
      PiBoardPrerender.viewed(view(board, q: 'zopf'))

      assert_equal 2, PiBoardPrerender.views(board.project).size
      assert_equal [1], PiBoardPrerender.views(board.project).map(&:first).uniq
    end
  end

  def test_views_are_forgotten_after_a_while
    with_backlog_board do |board|
      PiBoardPrerender.viewed(view(board))
      travel(PiBoardPrerender::RECENT + 1.minute) do
        assert_empty PiBoardPrerender.views(board.project)
      end
    end
  end

  def test_changes_in_a_short_time_make_one_job
    with_backlog_board do |board|
      assert_enqueued_jobs 1, only: PiBoardPrerenderJob do
        3.times { PiBoardPrerender.projects_changed([board.project.id]) }
      end
    end
  end

  # Redmine's default cache is a file store, which keeps an expired entry on disk
  # until it is read: a change after the gathering time still makes a job.
  def test_a_later_change_makes_another_job_also_with_the_file_store
    Dir.mktmpdir do |dir|
      ProgramBoardsController.cache_store = ActiveSupport::Cache::FileStore.new(dir)
      with_backlog_board do |board|
        assert_enqueued_jobs 2, only: PiBoardPrerenderJob do
          2.times do
            travel(PiBoardPrerender::GATHER + 1.second)
            PiBoardPrerender.projects_changed([board.project.id])
          end
        end
      end
    end
  end

  def test_a_change_to_an_issue_of_the_board_schedules_the_job
    with_backlog_board do |board|
      assert_enqueued_with(job: PiBoardPrerenderJob, args: [board.project.id]) { board.task }
    end
  end

  def test_with_the_inline_job_adapter_nothing_is_scheduled
    ActiveJob::Base.queue_adapter = :inline
    with_backlog_board do |board|
      PiBoardPrerenderJob.expects(:perform_now).never
      assert_nothing_raised { PiBoardPrerender.projects_changed([board.project.id]) }
    end
  end

  def test_without_caching_nothing_is_remembered_or_scheduled
    ProgramBoardsController.perform_caching = false
    with_backlog_board do |board|
      PiBoardPrerender.viewed(view(board))
      assert_no_enqueued_jobs { PiBoardPrerender.projects_changed([board.project.id]) }
      assert_empty PiBoardPrerender.views(board.project)
    end
  end

  # The job writes the data of each recent view to the cache; rendering the same
  # view again, as its board's refresh does, then finds it there.
  def test_the_job_renders_the_data_of_the_recent_views_into_the_cache
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      PiBoardPrerender.viewed(view(board))
      PiBoardPrerender.viewed(view(board, q: 'zopf'))

      assert_equal 4, grid_writes { PiBoardPrerenderJob.perform_now(board.project.id) } # the data and its gzip copy, per view
      assert_equal 0, grid_writes { PiBoardPrerenderJob.perform_now(board.project.id) }
    end
  end

  def grid_writes(&block)
    writes = 0
    counter = ->(*, payload) { writes += 1 if payload[:key].to_s.include?('pi_board/grid') }
    ActiveSupport::Notifications.subscribed(counter, 'write_fragment.action_controller', &block)
    writes
  end

  def test_the_job_skips_users_who_may_no_longer_see_the_board
    with_backlog_board do |board|
      outsider = User.generate!
      PiBoardPrerender.viewed(view(board, user: outsider))
      ProgramBoardsController.expects(:renderer).never
      PiBoardPrerenderJob.perform_now(board.project.id)
    end
  end
end
