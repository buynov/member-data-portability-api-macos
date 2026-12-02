import Foundation

public enum SectionPreset: String, CaseIterable, Identifiable, Sendable {
    case all
    case profile
    case network
    case activity
    case career
    case account

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: "All"
        case .profile: "Profile"
        case .network: "Network"
        case .activity: "Activity"
        case .career: "Career"
        case .account: "Account"
        }
    }
}

public enum DomainGroup: String, CaseIterable, Identifiable, Sendable {
    case profile
    case network
    case activity
    case messages
    case jobs
    case learning
    case account
    case ads
    case purchases
    case marketplace

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .profile: "Profile"
        case .network: "Network"
        case .activity: "Activity"
        case .messages: "Messages"
        case .jobs: "Jobs"
        case .learning: "Learning"
        case .account: "Account"
        case .ads: "Ads and inferences"
        case .purchases: "Purchases"
        case .marketplace: "Services"
        }
    }
}

public enum SnapshotDomain: String, CaseIterable, Identifiable, Sendable {
    case profile = "PROFILE"
    case profileSummary = "PROFILE_SUMMARY"
    case positions = "POSITIONS"
    case education = "EDUCATION"
    case skills = "SKILLS"
    case languages = "LANGUAGES"
    case certifications = "CERTIFICATIONS"
    case courses = "COURSES"
    case projects = "PROJECTS"
    case honors = "HONORS"
    case publications = "PUBLICATIONS"
    case patents = "PATENTS"
    case testScores = "TEST_SCORES"
    case organizations = "ORGANIZATIONS"
    case volunteeringExperiences = "VOLUNTEERING_EXPERIENCES"
    case causesYouCareAbout = "CAUSES_YOU_CARE_ABOUT"
    case richMedia = "RICH_MEDIA"

    case connections = "CONNECTIONS"
    case contacts = "CONTACTS"
    case memberFollowing = "MEMBER_FOLLOWING"
    case companyFollows = "COMPANY_FOLLOWS"
    case invitations = "INVITATIONS"
    case endorsements = "ENDORSEMENTS"
    case recommendations = "RECOMMENDATIONS"
    case groups = "GROUPS"
    case events = "EVENTS"

    case memberShareInfo = "MEMBER_SHARE_INFO"
    case instantReposts = "INSTANT_REPOSTS"
    case allComments = "ALL_COMMENTS"
    case allLikes = "ALL_LIKES"
    case allVotes = "ALL_VOTES"
    case articles = "ARTICLES"
    case actorSaveItem = "ACTOR_SAVE_ITEM"
    case searches = "SEARCHES"

    case inbox = "INBOX"
    case premiumNotes = "PREMIUM_NOTES"

    case jobApplications = "JOB_APPLICATIONS"
    case jobPostings = "JOB_POSTINGS"
    case jobSeekerPreferences = "JOB_SEEKER_PREFERENCES"
    case savedJobs = "SAVED_JOBS"
    case savedJobAlerts = "SAVED_JOB_ALERTS"
    case jobApplicantSavedAnswers = "JOB_APPLICANT_SAVED_ANSWERS"
    case talentQuestionSavedResponse = "TALENT_QUESTION_SAVED_RESPONSE"
    case easyApplyBlocking = "EASYAPPLY_BLOCKING"

    case learning = "LEARNING"
    case learningCoachAITakeout = "LEARNING_COACH_AI_TAKEOUT"
    case learningCoachInbox = "LEARNING_COACH_INBOX"
    case learningRoleplayInbox = "LEARNING_ROLEPLAY_INBOX"

    case registration = "REGISTRATION"
    case emailAddresses = "EMAIL_ADDRESSES"
    case phoneNumbers = "PHONE_NUMBERS"
    case login = "LOGIN"
    case accountHistory = "ACCOUNT_HISTORY"
    case securityChallengePipe = "SECURITY_CHALLENGE_PIPE"
    case identityCredentialsAndAssets = "IDENTITY_CREDENTIALS_AND_ASSETS"
    case trustedGraph = "TRUSTED_GRAPH"

    case adsClicked = "ADS_CLICKED"
    case adsLAN = "ADS_LAN"
    case adTargeting = "AD_TARGETING"
    case inferenceTakeout = "INFERENCE_TAKEOUT"

    case receipts = "RECEIPTS"
    case receiptsLBP = "RECEIPTS_LBP"

    case marketplaceEngagements = "MARKETPLACE_ENGAGEMENTS"
    case marketplaceProviders = "MARKETPLACE_PROVIDERS"
    case marketplaceOpportunities = "MARKETPLACE_OPPORTUNITIES"
    case reviews = "REVIEWS"

    public var id: String { rawValue }

    public var title: String { details.title }
    public var summary: String { details.summary }
    public var group: DomainGroup { details.group }
    public var sectionPreset: SectionPreset { details.preset }
    public var isSensitive: Bool { details.isSensitive }

    public func matches(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        return title.localizedCaseInsensitiveContains(trimmed)
            || rawValue.localizedCaseInsensitiveContains(trimmed)
            || summary.localizedCaseInsensitiveContains(trimmed)
    }

    private var details: Details {
        switch self {
        case .profile:
            Details("Profile", "The basic biographical information that makes up the member's LinkedIn profile.", .profile, false)
        case .profileSummary:
            Details("Profile summary", "Contains AI-generated profile summary.", .profile, false)
        case .positions:
            Details("Positions", "Job roles listed on the member's profile, including company names, titles, descriptions, locations, and dates.", .profile, false)
        case .education:
            Details("Education", "Schools listed on the member's profile, including dates attended, degrees earned, and activities participated in.", .profile, false)
        case .skills:
            Details("Skills", "Skills added to the member's profile.", .profile, false)
        case .languages:
            Details("Languages", "Languages listed by the member, along with their level of proficiency.", .profile, false)
        case .certifications:
            Details("Certifications", "Contains a list of certifications included in the member's profile.", .profile, false)
        case .courses:
            Details("Courses", "Courses listed on the member's profile.", .profile, false)
        case .projects:
            Details("Projects", "Projects listed on the member's profile.", .profile, false)
        case .honors:
            Details("Honors", "Honors listed on the member's profile.", .profile, false)
        case .publications:
            Details("Publications", "Publications listed on the member's profile.", .profile, false)
        case .patents:
            Details("Patents", "Information about any patents listed on the member's LinkedIn profile.", .profile, false)
        case .testScores:
            Details("Test scores", "Test scores listed on the member's profile.", .profile, false)
        case .organizations:
            Details("Organizations", "Organizations listed on the member's profile.", .profile, false)
        case .volunteeringExperiences:
            Details("Volunteering", "Contains volunteering experience. This includes an organization's name, role, cause, start and end date, and description.", .profile, false)
        case .causesYouCareAbout:
            Details("Causes", "Causes included on the member's profile.", .profile, false)
        case .richMedia:
            Details("Rich media", "Includes URLs to photos, videos, or documents shared on LinkedIn.", .profile, .activity, false)

        case .connections:
            Details("Connections", "Name, position, company, and connection date of 1st degree connections of the member.", .network, false)
        case .contacts:
            Details("Imported contacts", "Contacts imported on LinkedIn.", .network, true)
        case .memberFollowing:
            Details("People you follow", "A list of people you follow on LinkedIn.", .network, false)
        case .companyFollows:
            Details("Company follows", "A list of the entities (e.g., companies) that the member follows on LinkedIn.", .network, false)
        case .invitations:
            Details("Invitations", "Invitations that have been sent and received by the member.", .network, false)
        case .endorsements:
            Details("Endorsements", "Contains details of given and received endorsements.", .network, false)
        case .recommendations:
            Details("Recommendations", "The recommendations LinkedIn returned for this account. The snapshot has one RECOMMENDATIONS list.", .network, false)
        case .groups:
            Details("Groups", "LinkedIn groups that the member is a part of.", .network, false)
        case .events:
            Details("Events", "Events you've attended, declined after being invited to, or requested to attend.", .network, false)

        case .memberShareInfo:
            Details("Posts", "Contains all shared or re-shared posts, including date, URL, shared comments, and visibility status.", .activity, false)
        case .instantReposts:
            Details("Instant reposts", "Contains the repost date, time and link.", .activity, false)
        case .allComments:
            Details("Comments", "Comments you've made, excluding those on posts in Groups.", .activity, false)
        case .allLikes:
            Details("Reactions", "Contains the reaction type a member has made to a post.", .activity, false)
        case .allVotes:
            Details("Polls", "Contains information related to polls members have created and voted on.", .activity, false)
        case .articles:
            Details("Articles", "Articles authored by the member.", .activity, false)
        case .actorSaveItem:
            Details("Saved items", "Contains the saved date and URL of a post, article, or other content.", .activity, false)
        case .searches:
            Details("Searches", "A list of your recent searches on LinkedIn.", .activity, true)

        case .inbox:
            Details("Inbox", "Messages sent and received in the member's inbox.", .messages, .network, true)
        case .premiumNotes:
            Details("Premium notes", "Private notes you've added about your connections, including the connection's name, profile, and the note content.", .messages, .network, true)

        case .jobApplications:
            Details("Job applications", "Jobs that have been applied to by the user in the past.", .jobs, false)
        case .jobPostings:
            Details("Job postings", "Jobs that have been posted by the user.", .jobs, false)
        case .jobSeekerPreferences:
            Details("Job preferences", "Includes preferred job types, locations, industries, company sizes, dream companies, job titles, and activity level.", .jobs, false)
        case .savedJobs:
            Details("Saved jobs", "Contains information about jobs saved for future reference.", .jobs, false)
        case .savedJobAlerts:
            Details("Job alerts", "The member's job alerts including saved date and job alert URLs.", .jobs, false)
        case .jobApplicantSavedAnswers:
            Details("Saved application answers", "Contains the member's answer to basic job application questions.", .jobs, true)
        case .talentQuestionSavedResponse:
            Details("Saved screening answers", "Contains the member's answers to job application questions provided by the job poster.", .jobs, true)
        case .easyApplyBlocking:
            Details("Easy Apply records", "Provides user account records for job applications on third-party application tracking systems.", .jobs, true)

        case .learning:
            Details("Learning", "LinkedIn Learning videos that have been watched by the member.", .learning, .career, false)
        case .learningCoachAITakeout:
            Details("Learning Coach conversations", "Stores past conversations with LinkedIn Learning's chatbot, Learning Coach.", .learning, .career, true)
        case .learningCoachInbox:
            Details("Learning Coach inbox", "Stores past conversations with LinkedIn Learning's chatbot, Learning Coach.", .learning, .career, true)
        case .learningRoleplayInbox:
            Details("Learning role play", "Provides insights and feedback from interactive learning and real-world practice scenarios.", .learning, .career, true)

        case .registration:
            Details("Registration", "The date the member joined LinkedIn.", .account, false)
        case .emailAddresses:
            Details("Email addresses", "History of email addresses associated with the member's account, past or present.", .account, true)
        case .phoneNumbers:
            Details("Phone numbers", "Phone numbers linked to the member's LinkedIn account.", .account, true)
        case .login:
            Details("Logins", "Shows all the stored account logins for your account.", .account, true)
        case .accountHistory:
            Details("Account history", "Contains the date and time the member's account status changed within the last year.", .account, true)
        case .securityChallengePipe:
            Details("Security challenges", "Contains challenge event information when a member signs in from an unfamiliar device or has enabled two-step verification. This includes the date, IP address, user agent string, country/region, and challenge type.", .account, true)
        case .identityCredentialsAndAssets:
            Details("Identity credentials", "Contains private identity asset and credential data.", .account, true)
        case .trustedGraph:
            Details("Verifications", "Contains confirmed verification information related to identity, workplace, and educational institutions. This may include a workplace email or valid government-issued ID. LinkedIn partners with CLEAR, a third-party verification partner.", .account, true)

        case .adsClicked:
            Details("Ads clicked", "A list of ads you've clicked on.", .ads, .account, true)
        case .adsLAN:
            Details("Audience Network ads", "Contains LAN ads engagement information. This includes the date, LinkedIn's advertising identifier, corresponding web page or mobile application, and the action type.", .ads, .account, true)
        case .adTargeting:
            Details("Ad targeting", "Contains information used by LinkedIn to determine which ads to show you.", .ads, .account, true)
        case .inferenceTakeout:
            Details("Inferences", "Key inferences about you based on your LinkedIn profile and activity.", .ads, .account, true)

        case .receipts:
            Details("Receipts", "Details of purchases associated with the member's LinkedIn account.", .purchases, .account, true)
        case .receiptsLBP:
            Details("LinkedIn purchases", "Contains information related to the member's purchases of LinkedIn services.", .purchases, .account, true)

        case .marketplaceEngagements:
            Details("Service engagements", "Contains the event name, date and time, status, and external URL if the event organizer shared one.", .marketplace, .account, false)
        case .marketplaceProviders:
            Details("Service provider", "Contains information related to services a member provides on Services Marketplace.", .marketplace, .account, false)
        case .marketplaceOpportunities:
            Details("Service requests", "Contains information related to services a member is looking for on Services Marketplace.", .marketplace, .account, false)
        case .reviews:
            Details("Reviews", "Ratings and reviews provided by the member, including those for products, service providers, and LinkedIn Learning.", .marketplace, .account, false)
        }
    }

    private struct Details {
        var title: String
        var summary: String
        var group: DomainGroup
        var preset: SectionPreset
        var isSensitive: Bool

        init(_ title: String, _ summary: String, _ group: DomainGroup, _ isSensitive: Bool) {
            let preset: SectionPreset
            switch group {
            case .profile: preset = .profile
            case .network, .messages: preset = .network
            case .activity: preset = .activity
            case .jobs, .learning: preset = .career
            case .account, .ads, .purchases, .marketplace: preset = .account
            }
            self.init(title, summary, group, preset, isSensitive)
        }

        init(_ title: String, _ summary: String, _ group: DomainGroup, _ preset: SectionPreset, _ isSensitive: Bool) {
            self.title = title
            self.summary = summary
            self.group = group
            self.preset = preset
            self.isSensitive = isSensitive
        }
    }
}

public enum RecommendationSide: String, CaseIterable, Sendable {
    case received
    case given

    public var title: String {
        switch self {
        case .received: "Recommendations received"
        case .given: "Recommendations given"
        }
    }

    public var summary: String {
        switch self {
        case .received: "Recommendations other members wrote for you."
        case .given: "Recommendations you wrote for other members."
        }
    }

    public var exportName: String {
        switch self {
        case .received: "RECOMMENDATIONS_RECEIVED"
        case .given: "RECOMMENDATIONS_GIVEN"
        }
    }

    /// The snapshot uses the same fields for both directions, including Status. A row matches a side only when its fields name that side.
    public func matches(_ record: SnapshotRecord) -> Bool {
        let keys = record.fields.map { $0.key.lowercased() }
        let given = keys.contains { $0.contains("recommendee") || $0.contains("given") }
        let received = keys.contains { $0.contains("recommender") || $0.contains("received") }
        switch self {
        case .received:
            return received && !given
        case .given:
            return given && !received
        }
    }
}
