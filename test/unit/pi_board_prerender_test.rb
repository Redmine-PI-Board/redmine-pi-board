# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# After a change, the views of a board that were open recently are
# rendered ahead, so the boards find their data in the cache.
class PiBoardPrerenderTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include PiBoardBacklogSupport

  def setup
    @adapter = ActiveJob::Base.queue_adapter
    PiBoardCache.stubs(:enabled?).returns(true)
    ActiveJob::Base.queue_adapter = :test # Redmine's tests run jobs inline, which has no background
    PiBoardCache.stubs(:store).returns(ActiveSupport::Cache::MemoryStore.new)
  end

  def teardown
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

  # Redmine's file store failed now and then when two boards wrote the
  # list of recent views at once (load test); the board's page still opens.
  def test_a_failing_cache_does_not_fail_the_board
    with_backlog_board do |board|
      PiBoardCache.store.stubs(:write).raises(Errno::ENOENT, 'rename')
      assert_nothing_raised { PiBoardPrerender.viewed(view(board)) }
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
        3.times { PiBoardPrerender.boards_changed([board.project]) }
      end
    end
  end

  # Redmine's default cache is a file store, which keeps an expired entry on disk
  # until it is read: a change after the gathering time still makes a job.
  def test_a_later_change_makes_another_job_also_with_the_file_store
    Dir.mktmpdir do |dir|
      PiBoardCache.stubs(:store).returns(ActiveSupport::Cache::FileStore.new(dir))
      with_backlog_board do |board|
        assert_enqueued_jobs 2, only: PiBoardPrerenderJob do
          2.times do
            travel(PiBoardPrerender::GATHER + 1.second)
            PiBoardPrerender.boards_changed([board.project])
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

  def test_a_job_that_cannot_be_queued_does_not_fail_the_change
    with_backlog_board do |board|
      task = board.task
      travel(PiBoardPrerender::GATHER + 1.second) # past the job of creating the task
      PiBoardPrerenderJob.stubs(:set).raises(ActiveJob::EnqueueError, 'queue unavailable')
      Rails.logger.stubs(:warn)
      Rails.logger.expects(:warn).with(regexp_matches(/\API board pre-render not scheduled: .*queue unavailable/))

      assert task.update(subject: 'Saved anyway')
      assert_equal 'Saved anyway', task.reload.subject
    end
  end

  def test_with_the_inline_job_adapter_nothing_is_scheduled
    ActiveJob::Base.queue_adapter = :inline
    with_backlog_board do |board|
      # The inline adapter cannot wait; scheduling would raise and only log a warning.
      PiBoardPrerenderJob.expects(:set).never
      Rails.logger.expects(:warn).never
      PiBoardPrerender.boards_changed([board.project])
    end
  end

  def test_without_caching_nothing_is_remembered_or_scheduled
    PiBoardCache.stubs(:enabled?).returns(false)
    with_backlog_board do |board|
      PiBoardPrerender.viewed(view(board))
      assert_no_enqueued_jobs { PiBoardPrerender.boards_changed([board.project]) }
      assert_empty PiBoardPrerender.views(board.project)
    end
  end

  # The job builds the state of each recent view; run again with
  # nothing changed, it only checks them.
  def test_the_job_builds_the_state_of_the_recent_views
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      PiBoardPrerender.viewed(view(board))
      PiBoardPrerender.viewed(view(board, q: 'zopf'))

      assert_equal 2, builds { PiBoardPrerenderJob.perform_now(board.project.id) }
      assert_equal 0, builds { PiBoardPrerenderJob.perform_now(board.project.id) }
    end
  end

  def builds(&)
    count = 0
    ActiveSupport::Notifications.subscribed(->(*) { count += 1 }, 'build.pi_board', &)
    count
  end

  # The job runs with Rails' query cache, as a request does, but for several views one after the
  # other. Each view needs answers of its own: with those of the view before it, a card that changes
  # again while the job runs would keep its old place under the number of the new change.
  def test_a_card_that_changes_again_while_the_job_runs_is_read_anew_for_the_next_view
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'zopf')
      PiBoardPrerender.viewed(view(board))            # another board, which waits for the job
      PiBoardPrerender.viewed(view(board, q: 'zopf')) # the board that makes the changes
      PiBoardPrerenderJob.perform_now(board.project.id)
      task.reload.update!(subject: 'zopf, renamed')
      PiBoardState.background(view(board, q: 'zopf')).current # its own refresh: one change ahead of the other
      # Another process moves the card once the job has updated the first view. A write of another
      # connection leaves the answers this thread has cached (no reload here: it would clear them).
      moved = false
      meanwhile = lambda do |*|
        next if moved

        moved = true
        ActiveRecord::Base.uncached(dirties: false) { Issue.find(task.id).update!(fixed_version: board.version(2)) }
      end

      ActiveRecord::Base.cache do
        ActiveSupport::Notifications.subscribed(meanwhile, 'update.pi_board') { PiBoardPrerenderJob.perform_now(board.project.id) }
      end

      state = PiBoardState.background(view(board, q: 'zopf')).current
      assert_equal PiBoardChange.latest, state[:version]
      alpha = state[:data][:rows].find { |row| row[:key] == 'team:Alpha' }
      assert_equal [[], [task.id]], alpha[:cells].first(2).pluck(:cards)
    end
  end

  # A view that fails is left for the board's own refresh; the job goes on with the next one.
  def test_a_view_that_fails_to_render_does_not_stop_the_job
    with_backlog_board do |board|
      PiBoardPrerender.viewed(view(board))
      PiBoardPrerender.viewed(view(board, q: 'zopf'))
      PiBoardState.expects(:background).twice.raises(RuntimeError, 'cache full')
      Rails.logger.stubs(:warn)
      Rails.logger.expects(:warn).with(regexp_matches(/\API board pre-render of project #{board.project.id} failed: RuntimeError: cache full/)).twice

      assert_nothing_raised { PiBoardPrerenderJob.perform_now(board.project.id) }
      assert User.current.anonymous?
    end
  end

  def test_the_job_skips_users_who_may_no_longer_see_the_board
    with_backlog_board do |board|
      outsider = User.generate!
      PiBoardPrerender.viewed(view(board, user: outsider))
      PiBoardState.expects(:background).never
      PiBoardPrerenderJob.perform_now(board.project.id)
    end
  end
end
