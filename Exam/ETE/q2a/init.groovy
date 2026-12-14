// Runs at Jenkins start: creates the admin user and the pipeline job.
import jenkins.model.Jenkins
import hudson.security.*
import hudson.triggers.SCMTrigger
import hudson.plugins.git.*
import org.jenkinsci.plugins.workflow.job.WorkflowJob
import org.jenkinsci.plugins.workflow.cps.CpsScmFlowDefinition

def j = Jenkins.get()
def realm = new HudsonPrivateSecurityRealm(false)
realm.createAccount("admin", System.getenv("JENKINS_ADMIN_PASSWORD") ?: "admin")
j.setSecurityRealm(realm)
def auth = new FullControlOnceLoggedInAuthorizationStrategy()
auth.setAllowAnonymousRead(true) // the port is published on 127.0.0.1 only
j.setAuthorizationStrategy(auth)

if (j.getItem("catsvsdogs") == null) {
  def job = j.createProject(WorkflowJob, "catsvsdogs")
  def scm = new GitSCM([new UserRemoteConfig(System.getenv("GIT_URL"), null, null, null)],
                       [new BranchSpec("*/main")], null, null, [])
  job.setDefinition(new CpsScmFlowDefinition(scm, System.getenv("JENKINSFILE")))
  def trigger = new SCMTrigger("* * * * *") // check for new commits every minute
  job.addTrigger(trigger)
  trigger.start(job, true)
  job.save()
}
j.save()
