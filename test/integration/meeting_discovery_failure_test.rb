require "test_helper"
require "minitest/mock"

class MeetingDiscoveryFailureTest < ActionDispatch::IntegrationTest
  test "a broken city listing reaches the operator as a failed discovery run" do
    job = SolidQueue::Job.enqueue(Scrapers::DiscoverMeetingsJob.new)
    worker = SolidQueue::Process.register(kind: "Worker", pid: Process.pid, hostname: "test", name: SecureRandom.uuid)
    claim = SolidQueue::ReadyExecution.claim([ "default" ], 1, worker.id).sole
    assert_equal job.id, claim.job_id

    agent = Mechanize.new
    page = Mechanize::Page.new(URI(Scrapers::DiscoverMeetingsJob::MEETINGS_URL),
      { "content-type" => "text/html" }, "<html>Maintenance</html>", "200", agent)
    Mechanize.stub(:new, agent) do
      agent.stub(:get, page) do
        assert_raises(Scrapers::DiscoverMeetingsJob::UnrecognizedListing) { claim.perform }
      end
    end
    failure = SolidQueue::FailedExecution.find_by!(job_id: job.id)
    assert_includes failure.error.to_s, "Check the city listing"

    sign_in_as_admin User.create!(email_address: "queue-admin@example.test", admin: true, status: "active")
    get admin_jobs_path
    assert_response :success
    assert_select "tr", text: /Scrapers::DiscoverMeetingsJob.*UnrecognizedListing.*Retry/m
  end
end
