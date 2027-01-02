/**
 * CloudeX Learn LMS, BTX Studio, Shared Quiz, Analytics, Role & Storage API (/api/learn/*)
 */
import { validateBtxCoursePackage, mergeCoursesSafe } from './btx_engine.js';
import { EMK11003_COURSE, EMK11003_SUMMARY } from './emk11003_course.js';
import { SEM1_COURSES, SEM1_SUMMARIES } from './sem1_courses.js';

const AUDIT_RING_BUFFER = [];
let AUDIT_LAST_COMMIT_MS = 0;

function computeShard2(uid) {
  const s = String(uid || '00');
  let h = 2166136261;
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return ((h >>> 0) & 0xff).toString(16).padStart(2, '0');
}

export async function handleLearnApiRequest({
  request,
  url,
  env,
  repoId,
  token,
  caller,
  jsonResponse,
  corsHeaders,
  hfReadJson,
  hfCommitFile,
  hfCommitBatch,
  hfDeleteFile,
  hfListTree,
}) {
  if (!url.pathname.startsWith('/api/learn/')) return null;

  const safeSlug = (val) =>
    String(val || '')
      .trim()
      .replace(/[^a-zA-Z0-9_-]/g, '_')
      .slice(0, 80);

  const userProfilePath = (uid) => {
    const clean = safeSlug(uid);
    return `learn/users/profiles/${computeShard2(clean)}/${clean}.json`;
  };

  const userMasteryPath = (uid) => {
    const clean = safeSlug(uid);
    return `learn/users/mastery/${computeShard2(clean)}/${clean}.json`;
  };

  const readUserProfile = async (uid) => {
    if (!uid) return null;
    const sharded = await hfReadJson(repoId, token, userProfilePath(uid));
    if (sharded && sharded.uid) return sharded;
    const rolesDoc = await hfReadJson(repoId, token, 'learn/users/roles.json');
    return rolesDoc?.users?.[uid] || null;
  };

  const resolveCallerRole = async () => {
    if (!caller.authenticated) return 'guest';
    const uid = caller.cloudexId || '';
    const email = (caller.email || '').toLowerCase();
    if (email === 'server.bytex@gmail.com') {
      return 'admin';
    }
    if (uid) {
      const sharded = await hfReadJson(repoId, token, userProfilePath(uid));
      if (sharded?.role) return sharded.role;
    }
    const rolesDoc = (await hfReadJson(repoId, token, 'learn/users/roles.json')) || { users: {} };
    const usersMap = rolesDoc.users || {};
    if (uid && usersMap[uid]?.role) return usersMap[uid].role;
    // Note: Do NOT commit to shared roles.json on read-only student requests!
    // Default authenticated learners get 'student' with zero Git write contention at 1M users.
    return 'student';
  };

  const requireRole = async (allowedRoles) => {
    if (!caller.authenticated) {
      return { ok: false, res: jsonResponse({ ok: false, error: 'Authentication required' }, 401) };
    }
    const role = await resolveCallerRole();
    if (!allowedRoles.includes(role)) {
      return {
        ok: false,
        res: jsonResponse({ ok: false, error: `Permission denied for role "${role}"` }, 403),
      };
    }
    return { ok: true, role };
  };

  const countCourseStats = (course) => {
    const chapters = Array.isArray(course?.chapters) ? course.chapters : [];
    let lessons = 0;
    let quizzes = 0;
    let questions = 0;
    for (const ch of chapters) {
      lessons +=
        (Array.isArray(ch.lessons) ? ch.lessons.length : 0) +
        (Array.isArray(ch.noteBlocks) && ch.noteBlocks.length > 0 ? 1 : 0);
      const pools = [...(ch.quizzes || []), ...(ch.practiceExercises || []), ch.chapterTest].filter(Boolean);
      quizzes += pools.length;
      for (const qz of pools) {
        questions += Array.isArray(qz.questions) ? qz.questions.length : 0;
      }
    }
    return { chapters: chapters.length, lessons, quizzes, questions };
  };

  const recordAudit = async (eventType, target, result = 'success', detail = '') => {
    try {
      const now = new Date().toISOString();
      AUDIT_RING_BUFFER.unshift({
        id: 'aud_' + Date.now().toString(36) + '_' + Math.random().toString(36).slice(2, 5),
        eventType: String(eventType || 'event'),
        actor: caller.email || caller.cloudexId || 'system',
        target: String(target || ''),
        result: String(result || 'success'),
        detail: String(detail || '').slice(0, 240),
        timestamp: now,
      });
      if (AUDIT_RING_BUFFER.length < 5 && Date.now() - AUDIT_LAST_COMMIT_MS < 20000) {
        return;
      }
      const pending = AUDIT_RING_BUFFER.splice(0, AUDIT_RING_BUFFER.length);
      AUDIT_LAST_COMMIT_MS = Date.now();
      const doc = (await hfReadJson(repoId, token, 'learn/audit/logs.json')) || { logs: [] };
      const logs = [...pending, ...(Array.isArray(doc.logs) ? doc.logs : [])];
      await hfCommitFile(
        repoId,
        token,
        'learn/audit/logs.json',
        JSON.stringify({ updatedAt: now, logs: logs.slice(0, 300) }, null, 2),
        `Audit batch (${pending.length}): ${eventType}`
      ).catch(() => null);
    } catch (_) {}
  };

  const pushNotification = async ({ audience = 'all', targetUid = '', type = 'system', title, message, linkTab = 'dashboard' }) => {
    try {
      const now = new Date().toISOString();
      const doc = (await hfReadJson(repoId, token, 'learn/notifications/index.json')) || { items: [] };
      const items = Array.isArray(doc.items) ? [...doc.items] : [];
      items.unshift({
        id: 'ntf_' + Date.now().toString(36) + '_' + Math.random().toString(36).slice(2, 5),
        audience,
        targetUid,
        type,
        title: String(title || 'CloudeX Update').slice(0, 120),
        message: String(message || '').slice(0, 260),
        linkTab,
        createdAt: now,
      });
      await hfCommitFile(
        repoId,
        token,
        'learn/notifications/index.json',
        JSON.stringify({ updatedAt: now, items: items.slice(0, 200) }, null, 2),
        `Notification: ${type}`
      ).catch(() => null);
    } catch (_) {}
  };

  // Identity & Roles (Zero Git write contention on read, sharded user profile lookup)
  if (url.pathname === '/api/learn/me' && request.method === 'GET') {
    const [role, uRec, reqDoc] = await Promise.all([
      resolveCallerRole(),
      caller.cloudexId ? readUserProfile(caller.cloudexId) : Promise.resolve(null),
      hfReadJson(repoId, token, 'learn/users/role_requests.json'),
    ]);
    const verified = Boolean(uRec?.verified || role === 'admin' || role === 'instructor');
    const profileCompleted = Boolean(uRec?.profileCompleted || role === 'admin');
    const myRequest = caller.cloudexId
      ? ((reqDoc && reqDoc.requests) || []).find((r) => r.uid === caller.cloudexId) || null
      : null;
    return jsonResponse({
      ok: true,
      authenticated: caller.authenticated,
      uid: caller.cloudexId || '',
      email: caller.email || '',
      role,
      verified,
      profileCompleted,
      profile: uRec || null,
      institution: uRec?.institution || '',
      myRequest,
    });
  }

  // Cross-Device Mastery & Spaced-Repetition Sync (Sharded per user: O(1), zero lock contention)
  if (url.pathname === '/api/learn/mastery/sync' && (request.method === 'GET' || request.method === 'POST')) {
    if (!caller.authenticated || !caller.cloudexId) {
      return jsonResponse({ ok: false, error: 'Authentication required' }, 401);
    }
    const mPath = userMasteryPath(caller.cloudexId);
    const existing = (await hfReadJson(repoId, token, mPath)) || {
      uid: caller.cloudexId,
      xp: 0,
      streakDays: 0,
      lastStudyDate: '',
      completedLessonIds: [],
      completedQuizIds: [],
      mistakeQuestionIds: [],
      weakSubtopics: {},
      sm2Cards: {},
      updatedAt: '',
    };
    if (request.method === 'GET') {
      return jsonResponse({ ok: true, mastery: existing });
    }
    const body = await request.json().catch(() => ({}));
    const mergedLessons = Array.from(
      new Set([
        ...(Array.isArray(existing.completedLessonIds) ? existing.completedLessonIds : []),
        ...(Array.isArray(body.completedLessonIds) ? body.completedLessonIds : []),
      ])
    ).slice(0, 5000);
    const mergedQuizzes = Array.from(
      new Set([
        ...(Array.isArray(existing.completedQuizIds) ? existing.completedQuizIds : []),
        ...(Array.isArray(body.completedQuizIds) ? body.completedQuizIds : []),
      ])
    ).slice(0, 5000);
    const mergedMistakes = Array.isArray(body.mistakeQuestionIds)
      ? body.mistakeQuestionIds.slice(0, 1000)
      : existing.mistakeQuestionIds || [];

    const mergedSm2 = { ...(existing.sm2Cards || {}) };
    if (body.sm2Cards && typeof body.sm2Cards === 'object') {
      for (const [cardId, card] of Object.entries(body.sm2Cards)) {
        const prev = mergedSm2[cardId];
        if (!prev || Number(card?.updatedAtMs || 0) >= Number(prev?.updatedAtMs || 0)) {
          mergedSm2[cardId] = card;
        }
      }
    }

    const mergedWeak = { ...(existing.weakSubtopics || {}) };
    if (body.weakSubtopics && typeof body.weakSubtopics === 'object') {
      for (const [topic, score] of Object.entries(body.weakSubtopics)) {
        mergedWeak[topic] = Number(score || 0);
      }
    }

    const nextMastery = {
      uid: caller.cloudexId,
      xp: Math.max(Number(existing.xp || 0), Number(body.xp || 0)),
      streakDays: Math.max(Number(existing.streakDays || 0), Number(body.streakDays || 0)),
      lastStudyDate:
        String(body.lastStudyDate || '') >= String(existing.lastStudyDate || '')
          ? String(body.lastStudyDate || existing.lastStudyDate || '')
          : String(existing.lastStudyDate || ''),
      completedLessonIds: mergedLessons,
      completedQuizIds: mergedQuizzes,
      mistakeQuestionIds: mergedMistakes,
      weakSubtopics: mergedWeak,
      sm2Cards: mergedSm2,
      updatedAt: new Date().toISOString(),
    };

    await hfCommitFile(
      repoId,
      token,
      mPath,
      JSON.stringify(nextMastery, null, 2),
      `Sync eLearning mastery for ${caller.cloudexId}`
    );
    return jsonResponse({ ok: true, mastery: nextMastery });
  }

  // First-Time Account Onboarding (Student Academic Profile or Lecturer Verification Submission)
  if (url.pathname === '/api/learn/profile/onboarding' && request.method === 'POST') {
    if (!caller.authenticated || !caller.cloudexId) {
      return jsonResponse({ ok: false, error: 'Authentication required' }, 401);
    }
    const body = await request.json().catch(() => null);
    if (!body || typeof body !== 'object') {
      return jsonResponse({ ok: false, error: 'Invalid onboarding payload' }, 400);
    }
    const accountType = body.accountType === 'lecturer' ? 'lecturer' : 'student';
    const fullName = String(body.fullName || '').trim().slice(0, 120);
    const username = String(body.username || '')
      .trim()
      .toLowerCase()
      .replace(/[^a-z0-9_.]/g, '')
      .slice(0, 40);
    const institution = String(body.institution || '').trim().slice(0, 160);
    if (!fullName || !username) {
      return jsonResponse({ ok: false, error: 'Full name and username are required' }, 400);
    }

    const existing = (await readUserProfile(caller.cloudexId)) || {};
    const currentRole = existing.role || (await resolveCallerRole());
    const now = new Date().toISOString();

    const updatedUser = {
      ...existing,
      uid: caller.cloudexId,
      email: caller.email || existing.email || '',
      role: currentRole === 'guest' ? 'student' : currentRole,
      fullName,
      username,
      institution,
      accountType,
      profileCompleted: true,
      updatedAt: now,
    };

    if (accountType === 'student') {
      updatedUser.programName = String(body.programName || '').trim().slice(0, 160);
      updatedUser.studyDurationYears = String(body.studyDurationYears || '').trim().slice(0, 40);
      updatedUser.startYear = String(body.startYear || '').trim().slice(0, 20);
      updatedUser.endYear = String(body.endYear || '').trim().slice(0, 20);
    } else {
      updatedUser.teachingSubject = String(body.teachingSubject || '').trim().slice(0, 160);
      updatedUser.subjectCode = String(body.subjectCode || '').trim().toUpperCase().slice(0, 40);
      updatedUser.staffId = String(body.staffId || '').trim().slice(0, 60);
    }

    // Write to per-user sharded profile file (zero global roles.json lock contention!)
    await hfCommitFile(
      repoId,
      token,
      userProfilePath(caller.cloudexId),
      JSON.stringify(updatedUser, null, 2),
      `Complete sharded onboarding profile for ${caller.cloudexId}`
    );

    let submittedRequest = null;
    if (accountType === 'lecturer' && updatedUser.role !== 'admin' && updatedUser.role !== 'instructor') {
      const reqDoc = (await hfReadJson(repoId, token, 'learn/users/role_requests.json')) || { requests: [] };
      const list = Array.isArray(reqDoc.requests) ? [...reqDoc.requests] : [];
      submittedRequest = {
        id: 'req_' + safeSlug(caller.cloudexId) + '_' + Date.now().toString(36),
        uid: caller.cloudexId,
        email: caller.email || '',
        username,
        requestedRole: 'instructor',
        fullName,
        institution: institution || 'CloudeX Educator',
        idNumber: updatedUser.staffId || updatedUser.subjectCode || '',
        teachingSubject: updatedUser.teachingSubject || '',
        subjectCode: updatedUser.subjectCode || '',
        note: `Subject: ${updatedUser.teachingSubject || '-'} (${updatedUser.subjectCode || '-'})`,
        status: 'pending',
        createdAt: now,
        updatedAt: now,
      };
      const existingIdx = list.findIndex((r) => r.uid === caller.cloudexId);
      if (existingIdx >= 0) list[existingIdx] = submittedRequest;
      else list.unshift(submittedRequest);

      await hfCommitFile(
        repoId,
        token,
        'learn/users/role_requests.json',
        JSON.stringify({ updatedAt: now, requests: list }, null, 2),
        `Auto lecturer verification request from ${fullName}`
      );
    }

    return jsonResponse({
      ok: true,
      profile: updatedUser,
      request: submittedRequest,
    });
  }

  // Student / Lecturer Verification Request Flow
  if (url.pathname === '/api/learn/role-request' && request.method === 'POST') {
    if (!caller.authenticated || !caller.cloudexId) {
      return jsonResponse({ ok: false, error: 'Please sign in first to submit a role request' }, 401);
    }
    const body = await request.json().catch(() => null);
    const requestedRole = body?.requestedRole === 'instructor' ? 'instructor' : 'student';
    const fullName = String(body?.fullName || '').trim().slice(0, 120);
    const institution = String(body?.institution || '').trim().slice(0, 160);
    const idNumber = String(body?.idNumber || '').trim().slice(0, 80);
    const note = String(body?.note || '').trim().slice(0, 400);
    if (!fullName || !institution) {
      return jsonResponse({ ok: false, error: 'Full name and institution/school are required' }, 400);
    }
    const reqDoc = (await hfReadJson(repoId, token, 'learn/users/role_requests.json')) || { requests: [] };
    const list = Array.isArray(reqDoc.requests) ? [...reqDoc.requests] : [];
    const now = new Date().toISOString();
    const entry = {
      id: 'req_' + safeSlug(caller.cloudexId) + '_' + Date.now().toString(36),
      uid: caller.cloudexId,
      email: caller.email || '',
      requestedRole,
      fullName,
      institution,
      idNumber,
      note,
      status: 'pending',
      createdAt: now,
      updatedAt: now,
    };
    const existingIdx = list.findIndex((r) => r.uid === caller.cloudexId);
    if (existingIdx >= 0) list[existingIdx] = entry;
    else list.unshift(entry);

    await hfCommitFile(
      repoId,
      token,
      'learn/users/role_requests.json',
      JSON.stringify({ updatedAt: now, requests: list }, null, 2),
      `Role verification request from ${caller.email || caller.cloudexId}`
    );
    return jsonResponse({ ok: true, request: entry });
  }

  if (url.pathname === '/api/learn/role-requests' && request.method === 'GET') {
    if (!caller.authenticated) {
      return jsonResponse({ ok: false, error: 'Authentication required' }, 401);
    }
    const role = await resolveCallerRole();
    const reqDoc = (await hfReadJson(repoId, token, 'learn/users/role_requests.json')) || { requests: [] };
    const all = Array.isArray(reqDoc.requests) ? reqDoc.requests : [];
    const list = role === 'admin' ? all : all.filter((r) => r.uid === caller.cloudexId);
    return jsonResponse({ ok: true, requests: list });
  }

  if (url.pathname === '/api/learn/role-requests/review' && request.method === 'POST') {
    const gate = await requireRole(['admin']);
    if (!gate.ok) return gate.res;
    const body = await request.json().catch(() => null);
    const requestId = String(body?.requestId || '').trim();
    const action = body?.action === 'approve' ? 'approve' : 'reject';
    if (!requestId) return jsonResponse({ ok: false, error: 'Missing requestId' }, 400);

    const reqDoc = (await hfReadJson(repoId, token, 'learn/users/role_requests.json')) || { requests: [] };
    const list = Array.isArray(reqDoc.requests) ? [...reqDoc.requests] : [];
    const idx = list.findIndex((r) => r.id === requestId);
    if (idx < 0) return jsonResponse({ ok: false, error: 'Request not found' }, 404);

    const now = new Date().toISOString();
    const reqItem = {
      ...list[idx],
      status: action === 'approve' ? 'approved' : 'rejected',
      reviewedBy: caller.email || caller.cloudexId || 'admin',
      updatedAt: now,
    };
    list[idx] = reqItem;

    if (action === 'approve') {
      const rolesDoc = (await hfReadJson(repoId, token, 'learn/users/roles.json')) || { users: {} };
      const usersMap = rolesDoc.users || {};
      const shardedExisting = (await readUserProfile(reqItem.uid)) || {};
      const approvedProfile = {
        ...shardedExisting,
        ...(usersMap[reqItem.uid] || {}),
        uid: reqItem.uid,
        email: reqItem.email || shardedExisting.email || usersMap[reqItem.uid]?.email || '',
        fullName: reqItem.fullName,
        institution: reqItem.institution,
        role: reqItem.requestedRole,
        verified: true,
        verifiedAt: now,
        updatedAt: now,
      };
      usersMap[reqItem.uid] = approvedProfile;
      const commitFn = hfCommitBatch || null;
      if (commitFn) {
        await commitFn(
          repoId,
          token,
          [
            { path: userProfilePath(reqItem.uid), content: JSON.stringify(approvedProfile, null, 2) },
            { path: 'learn/users/roles.json', content: JSON.stringify({ users: usersMap }, null, 2) },
          ],
          `Approve ${reqItem.requestedRole} verification for ${reqItem.uid}`
        );
      } else {
        await hfCommitFile(
          repoId,
          token,
          userProfilePath(reqItem.uid),
          JSON.stringify(approvedProfile, null, 2),
          `Approve sharded profile for ${reqItem.uid}`
        );
        await hfCommitFile(
          repoId,
          token,
          'learn/users/roles.json',
          JSON.stringify({ users: usersMap }, null, 2),
          `Approve ${reqItem.requestedRole} verification for ${reqItem.uid}`
        );
      }
    }

    await hfCommitFile(
      repoId,
      token,
      'learn/users/role_requests.json',
      JSON.stringify({ updatedAt: now, requests: list }, null, 2),
      `${action} role request ${requestId}`
    );
    await recordAudit('lecturer_verification_' + action, reqItem.uid, 'success', `${reqItem.fullName} (${reqItem.requestedRole})`);
    await pushNotification({
      audience: 'user',
      targetUid: reqItem.uid,
      type: 'verification_result',
      title: action === 'approve' ? 'Account Verification Approved' : 'Verification Request Update',
      message: action === 'approve'
        ? `Your ${reqItem.requestedRole === 'instructor' ? 'Verified Lecturer' : 'Verified Student'} status is now active.`
        : 'Your verification request was not approved. Please review your details in Profile.',
      linkTab: 'profile',
    });
    return jsonResponse({ ok: true, request: reqItem });
  }

  if (url.pathname === '/api/learn/users' && request.method === 'GET') {
    const gate = await requireRole(['admin']);
    if (!gate.ok) return gate.res;
    const rolesDoc = (await hfReadJson(repoId, token, 'learn/users/roles.json')) || { users: {} };
    return jsonResponse({ ok: true, users: Object.values(rolesDoc.users || {}) });
  }

  if (url.pathname === '/api/learn/users/role' && request.method === 'POST') {
    const gate = await requireRole(['admin']);
    if (!gate.ok) return gate.res;
    const body = await request.json().catch(() => null);
    const targetUid = String(body?.uid || '').trim();
    const newRole = String(body?.role || '').trim();
    if (!targetUid || !['student', 'instructor', 'admin'].includes(newRole)) {
      return jsonResponse({ ok: false, error: 'Invalid uid or role' }, 400);
    }
    const rolesDoc = (await hfReadJson(repoId, token, 'learn/users/roles.json')) || { users: {} };
    const usersMap = rolesDoc.users || {};
    const shardedExisting = (await readUserProfile(targetUid)) || {};
    const updatedTarget = {
      ...shardedExisting,
      ...(usersMap[targetUid] || {}),
      uid: targetUid,
      email: body?.email || shardedExisting.email || usersMap[targetUid]?.email || '',
      role: newRole,
      updatedAt: new Date().toISOString(),
    };
    usersMap[targetUid] = updatedTarget;
    if (hfCommitBatch) {
      await hfCommitBatch(
        repoId,
        token,
        [
          { path: userProfilePath(targetUid), content: JSON.stringify(updatedTarget, null, 2) },
          { path: 'learn/users/roles.json', content: JSON.stringify({ users: usersMap }, null, 2) },
        ],
        `Update role for ${targetUid} -> ${newRole}`
      );
    } else {
      await hfCommitFile(
        repoId,
        token,
        'learn/users/roles.json',
        JSON.stringify({ users: usersMap }, null, 2),
        `Update role for ${targetUid} -> ${newRole}`
      );
    }
    return jsonResponse({ ok: true, user: updatedTarget });
  }

  // Courses (Hugging Face learn/index.json is authoritative once populated;
  // built-in SEM1_SUMMARIES is only used as fallback if HF index is missing/unreachable)
  if (url.pathname === '/api/learn/courses' && request.method === 'GET') {
    const idx = await hfReadJson(repoId, token, 'learn/index.json');
    const hasAuthoritativeHfIndex = idx && Array.isArray(idx.courses);
    const builtInSummaries =
      Array.isArray(SEM1_SUMMARIES) && SEM1_SUMMARIES.length > 0
        ? SEM1_SUMMARIES
        : [EMK11003_SUMMARY];
    const allCourses = hasAuthoritativeHfIndex ? [...idx.courses] : [...builtInSummaries];
    const includeArchived = url.searchParams.get('includeArchived') === '1';
    const courses = includeArchived
      ? allCourses
      : allCourses.filter((c) => c && c.status !== 'archived');
    return jsonResponse({
      ok: true,
      source: hasAuthoritativeHfIndex ? 'huggingface' : 'fallback',
      courses,
    });
  }

  if (url.pathname === '/api/learn/course' && request.method === 'GET') {
    const id = safeSlug(url.searchParams.get('id'));
    if (!id) return jsonResponse({ ok: false, error: 'Missing course id' }, 400);
    const course = await hfReadJson(repoId, token, `learn/courses/${id}.json`);
    if (course) return jsonResponse({ ok: true, course });
    const sem1Match = (SEM1_COURSES || []).find((c) => c && c.id === id);
    if (sem1Match) return jsonResponse({ ok: true, course: sem1Match });
    if (id === EMK11003_COURSE.id) return jsonResponse({ ok: true, course: EMK11003_COURSE });
    return jsonResponse({ ok: false, error: 'Course not found' }, 404);
  }

  if (url.pathname === '/api/learn/course' && request.method === 'POST') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const body = await request.json().catch(() => null);
    if (!body || typeof body !== 'object') {
      return jsonResponse({ ok: false, error: 'Invalid JSON body' }, 400);
    }

    const now = new Date().toISOString();
    const mergeTargetId = safeSlug(body.mergeTargetId);
    const mergeMode = String(body.mergeMode || 'append_skip_duplicates');
    let courseToSave = null;
    let courseId = '';

    if (mergeTargetId) {
      const existing = await hfReadJson(repoId, token, `learn/courses/${mergeTargetId}.json`);
      if (!existing) {
        return jsonResponse({ ok: false, error: 'Merge target course not found' }, 404);
      }
      courseToSave = mergeCoursesSafe(existing, body, mergeMode);
      courseToSave.updatedBy = caller.cloudexId || caller.email || 'admin';
      courseId = mergeTargetId;
    } else {
      courseId = safeSlug(body.id || body.courseCode || body.code || `course_${Date.now()}`);
      if (!courseId) return jsonResponse({ ok: false, error: 'Invalid course id' }, 400);
      courseToSave = {
        ...body,
        id: courseId,
        status: body.status || 'published',
        updatedAt: now,
        ownerId: body.ownerId || caller.cloudexId || '',
        ownerEmail: body.ownerEmail || caller.email || '',
      };
    }

    const validation = validateBtxCoursePackage({
      fileName: `${courseId}.btx`,
      manifestJson: { format: 'btx', packageId: courseId, title: courseToSave.title },
      courseJson: courseToSave,
    });

    // Snapshot previous version before saving so published content is always recoverable
    const existingBeforeSave = await hfReadJson(repoId, token, `learn/courses/${courseId}.json`);
    if (existingBeforeSave) {
      const vDoc = (await hfReadJson(repoId, token, `learn/course_versions/${courseId}.json`)) || { versions: [] };
      const versions = Array.isArray(vDoc.versions) ? [...vDoc.versions] : [];
      versions.unshift({
        versionId: 'v_' + Date.now().toString(36),
        versionNumber: String(existingBeforeSave.version || ('1.0.' + versions.length)),
        timestamp: now,
        editor: caller.email || caller.cloudexId || 'admin',
        changeNote: String(body.changeNote || (mergeTargetId ? `Merged package (${mergeMode})` : 'Course updated')),
        status: existingBeforeSave.status || 'published',
        snapshot: existingBeforeSave,
      });
      await hfCommitFile(
        repoId,
        token,
        `learn/course_versions/${courseId}.json`,
        JSON.stringify({ courseId, updatedAt: now, versions: versions.slice(0, 15) }, null, 2),
        `Snapshot version for ${courseId}`
      ).catch(() => null);
    }

    await hfCommitFile(
      repoId,
      token,
      `learn/courses/${courseId}.json`,
      JSON.stringify(courseToSave, null, 2),
      `Save CloudeX Learn course ${courseId}`
    );

    const stats = countCourseStats(courseToSave);
    const idx = (await hfReadJson(repoId, token, 'learn/index.json')) || { courses: [] };
    const list = Array.isArray(idx.courses) ? [...idx.courses] : [];
    const meta = {
      id: courseId,
      code: courseToSave.courseCode || courseToSave.code || courseId.toUpperCase(),
      courseCode: courseToSave.courseCode || courseToSave.code || courseId.toUpperCase(),
      title: courseToSave.title || 'Untitled Course',
      summary: courseToSave.description || courseToSave.summary || '',
      description: courseToSave.description || courseToSave.summary || '',
      category: courseToSave.category || 'General',
      status: courseToSave.status || 'published',
      version: courseToSave.version || '1.0.0',
      chapterCount: stats.chapters,
      lessonCount: stats.lessons,
      quizCount: stats.quizzes,
      questionCount: stats.questions,
      updatedAt: now,
      ownerId: courseToSave.ownerId || '',
      ownerEmail: courseToSave.ownerEmail || '',
    };
    const existingIdx = list.findIndex((c) => c.id === courseId);
    if (existingIdx >= 0) list[existingIdx] = meta;
    else list.unshift(meta);

    await hfCommitFile(
      repoId,
      token,
      'learn/index.json',
      JSON.stringify({ updatedAt: now, courses: list }, null, 2),
      `Update learn index for ${courseId}`
    );

    await recordAudit(
      mergeTargetId ? 'course_merged' : (existingBeforeSave ? 'course_updated' : 'course_created'),
      courseId,
      'success',
      `Status: ${courseToSave.status || 'published'}`
    );
    if ((courseToSave.status || 'published') === 'published') {
      const titleStr = typeof courseToSave.title === 'object' ? (courseToSave.title.en || courseToSave.title.ms || courseId) : String(courseToSave.title || courseId);
      await pushNotification({
        audience: 'all',
        type: existingBeforeSave ? 'course_updated' : 'course_published',
        title: existingBeforeSave ? 'Course Updated' : 'New Course Published',
        message: `${titleStr} (${courseToSave.courseCode || courseId}) is now available.`,
        linkTab: 'courses',
      });
    }

    return jsonResponse({ ok: true, course: courseToSave, meta, validation });
  }

  if (url.pathname === '/api/learn/course' && request.method === 'DELETE') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const id = safeSlug(url.searchParams.get('id'));
    if (!id) return jsonResponse({ ok: false, error: 'Missing course id' }, 400);

    await hfDeleteFile(repoId, token, `learn/courses/${id}.json`, `Delete course ${id}`).catch(() => null);
    const idx = (await hfReadJson(repoId, token, 'learn/index.json')) || { courses: [] };
    const list = Array.isArray(idx.courses) ? idx.courses.filter((c) => c.id !== id) : [];
    await hfCommitFile(
      repoId,
      token,
      'learn/index.json',
      JSON.stringify({ updatedAt: new Date().toISOString(), courses: list }, null, 2),
      `Remove ${id} from learn index`
    );
    return jsonResponse({ ok: true });
  }

  // BTX Studio Packages
  if (url.pathname === '/api/learn/packages' && request.method === 'GET') {
    const idx = await hfReadJson(repoId, token, 'learn/packages/index.json');
    return jsonResponse({ ok: true, packages: Array.isArray(idx?.packages) ? idx.packages : [] });
  }

  if (url.pathname === '/api/learn/packages' && request.method === 'POST') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const body = await request.json().catch(() => null);
    if (!body || typeof body !== 'object') {
      return jsonResponse({ ok: false, error: 'Invalid package payload' }, 400);
    }
    const pkgId = safeSlug(body.id || `pkg_${Date.now()}`);
    const now = new Date().toISOString();
    const record = {
      id: pkgId,
      fileName: String(body.fileName || `${pkgId}.btx`),
      courseId: String(body.courseId || ''),
      courseCode: String(body.courseCode || 'BTX'),
      title: body.title || 'BTX Package',
      version: String(body.version || '1.0.0'),
      fileSizeBytes: Number(body.fileSizeBytes || 0),
      chapters: Number(body.chapters || 0),
      lessons: Number(body.lessons || 0),
      quizzes: Number(body.quizzes || 0),
      questions: Number(body.questions || 0),
      validationStatus: String(body.validationStatus || 'valid'),
      validationReport: body.validationReport || null,
      status: String(body.status || 'published'),
      uploadedBy: caller.email || caller.cloudexId || 'admin',
      modifiedAt: now,
    };
    await hfCommitFile(
      repoId,
      token,
      `learn/packages/${pkgId}.json`,
      JSON.stringify(record, null, 2),
      `Save BTX package record ${pkgId}`
    );
    const idx = (await hfReadJson(repoId, token, 'learn/packages/index.json')) || { packages: [] };
    const list = Array.isArray(idx.packages) ? [...idx.packages] : [];
    const { validationReport: _omit, ...summary } = record;
    const pos = list.findIndex((p) => p.id === pkgId);
    if (pos >= 0) list[pos] = summary;
    else list.unshift(summary);
    await hfCommitFile(
      repoId,
      token,
      'learn/packages/index.json',
      JSON.stringify({ updatedAt: now, packages: list }, null, 2),
      `Update BTX packages index (${pkgId})`
    );
    return jsonResponse({ ok: true, package: record });
  }

  if (url.pathname === '/api/learn/packages' && request.method === 'DELETE') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const id = safeSlug(url.searchParams.get('id'));
    if (!id) return jsonResponse({ ok: false, error: 'Missing package id' }, 400);
    await hfDeleteFile(repoId, token, `learn/packages/${id}.json`, `Delete package ${id}`).catch(() => null);
    const idx = (await hfReadJson(repoId, token, 'learn/packages/index.json')) || { packages: [] };
    const list = Array.isArray(idx.packages) ? idx.packages.filter((p) => p.id !== id) : [];
    await hfCommitFile(
      repoId,
      token,
      'learn/packages/index.json',
      JSON.stringify({ updatedAt: new Date().toISOString(), packages: list }, null, 2),
      `Remove ${id} from packages index`
    );
    return jsonResponse({ ok: true });
  }

  // Shared Quizzes
  if (url.pathname === '/api/learn/shares' && request.method === 'GET') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const idx = await hfReadJson(repoId, token, 'learn/shared_quizzes/index.json');
    return jsonResponse({ ok: true, shares: Array.isArray(idx?.shares) ? idx.shares : [] });
  }

  if (url.pathname === '/api/learn/share-quiz' && request.method === 'POST') {
    const body = await request.json().catch(() => null);
    if (!body || !Array.isArray(body.questions) || body.questions.length === 0) {
      return jsonResponse({ ok: false, error: 'Quiz must contain at least 1 question' }, 400);
    }
    const roleCheck = await requireRole(['instructor', 'admin']);
    const isStaff = Boolean(roleCheck?.ok);
    const trimmedQuestions = isStaff ? body.questions : body.questions.slice(0, 50);
    const requestedId = isStaff ? safeSlug(body.shareId) : '';
    const shareId =
      requestedId ||
      `qz_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 7)}`;
    const now = new Date().toISOString();
    const payload = {
      shareId,
      courseId: String(body.courseId || '').slice(0, 80),
      courseTitle: String(body.courseTitle || '').slice(0, 160),
      title: String(body.title || 'Shared CloudeX Quiz').slice(0, 160),
      questions: trimmedQuestions,
      enabled: body.enabled !== false,
      attemptLimit: isStaff ? Number(body.attemptLimit || 0) : 0,
      expiresAt: body.expiresAt || null,
      settings: body.settings || { shuffleQuestions: true, shuffleOptions: true, timeLimitMinutes: 0 },
      createdBy: caller.email || caller.cloudexId || (isStaff ? 'admin' : 'student'),
      createdAt: body.createdAt || now,
      updatedAt: now,
    };
    await hfCommitFile(
      repoId,
      token,
      `learn/shared_quizzes/${shareId}.json`,
      JSON.stringify(payload, null, 2),
      `Save shared quiz ${shareId}`
    );
    const idx = (await hfReadJson(repoId, token, 'learn/shared_quizzes/index.json')) || { shares: [] };
    const list = Array.isArray(idx.shares) ? [...idx.shares] : [];
    const shareUrl = `${url.origin}/quiz/${shareId}`;
    const meta = {
      shareId,
      title: payload.title,
      courseId: payload.courseId,
      questionCount: payload.questions.length,
      enabled: payload.enabled,
      attemptLimit: payload.attemptLimit,
      expiresAt: payload.expiresAt,
      createdAt: payload.createdAt,
      shareUrl,
    };
    const pos = list.findIndex((s) => s.shareId === shareId);
    if (pos >= 0) list[pos] = meta;
    else list.unshift(meta);
    await hfCommitFile(
      repoId,
      token,
      'learn/shared_quizzes/index.json',
      JSON.stringify({ updatedAt: now, shares: list.slice(0, 500) }, null, 2),
      `Update shared quizzes index (${shareId})`
    );
    return jsonResponse({ ok: true, shareId, code: shareId, shareUrl, meta });
  }

  if (url.pathname === '/api/learn/share-quiz' && request.method === 'GET') {
    const id = safeSlug(url.searchParams.get('id') || url.searchParams.get('code'));
    if (!id) return jsonResponse({ ok: false, error: 'Missing share id' }, 400);
    const quiz = await hfReadJson(repoId, token, `learn/shared_quizzes/${id}.json`);
    if (!quiz) return jsonResponse({ ok: false, error: 'Shared quiz not found' }, 404);
    if (quiz.enabled === false) {
      return jsonResponse({ ok: false, error: 'This shared quiz link is currently disabled.' }, 403);
    }
    if (quiz.expiresAt && new Date(quiz.expiresAt).getTime() < Date.now()) {
      return jsonResponse({ ok: false, error: 'This shared quiz link has expired.' }, 410);
    }
    return jsonResponse({ ok: true, quiz });
  }

  // Attempts, Analytics & CSV
  if (url.pathname === '/api/learn/submit-attempt' && request.method === 'POST') {
    const body = await request.json().catch(() => null);
    if (!body || typeof body !== 'object') {
      return jsonResponse({ ok: false, error: 'Invalid attempt payload' }, 400);
    }
    const attemptId = `att_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`;
    const now = new Date().toISOString();
    const attempt = {
      attemptId,
      shareId: body.shareId || '',
      courseId: body.courseId || '',
      chapterId: body.chapterId || '',
      assessmentType: body.assessmentType || 'interactive_quiz',
      quizTitle: body.quizTitle || 'Quiz Attempt',
      participantName: String(body.learnerName || body.participantName || 'Guest').slice(0, 80),
      learnerName: String(body.learnerName || body.participantName || 'Guest').slice(0, 80),
      participantUid: caller.authenticated ? caller.cloudexId || '' : '',
      score: Number(body.score || 0),
      total: Number(body.total || 0),
      percentage: Number(body.percentage || 0),
      timeTakenSeconds: Number(body.timeTakenSeconds || 0),
      answers: body.answers || {},
      questionResults: Array.isArray(body.questionResults) ? body.questionResults : [],
      submittedAt: body.submittedAt || now,
    };
    await hfCommitFile(
      repoId,
      token,
      `learn/attempts/records/${attemptId}.json`,
      JSON.stringify(attempt, null, 2),
      `Save quiz attempt ${attemptId}`
    );
    const idx = (await hfReadJson(repoId, token, 'learn/attempts/index.json')) || { attempts: [] };
    const list = Array.isArray(idx.attempts) ? [...idx.attempts] : [];
    list.unshift({
      attemptId: attempt.attemptId,
      shareId: attempt.shareId,
      courseId: attempt.courseId,
      chapterId: attempt.chapterId,
      assessmentType: attempt.assessmentType,
      quizTitle: attempt.quizTitle,
      participantName: attempt.participantName,
      learnerName: attempt.learnerName,
      score: attempt.score,
      total: attempt.total,
      percentage: attempt.percentage,
      timeTakenSeconds: attempt.timeTakenSeconds,
      questionResults: attempt.questionResults,
      submittedAt: attempt.submittedAt,
    });
    await hfCommitFile(
      repoId,
      token,
      'learn/attempts/index.json',
      JSON.stringify({ updatedAt: now, attempts: list.slice(0, 500) }, null, 2),
      `Update attempts index (${attemptId})`
    );
    return jsonResponse({ ok: true, attemptId });
  }

  if (url.pathname === '/api/learn/attempts' && request.method === 'GET') {
    const idx = await hfReadJson(repoId, token, 'learn/attempts/index.json');
    const attempts = Array.isArray(idx?.attempts) ? idx.attempts : [];
    return jsonResponse({ ok: true, attempts });
  }

  if (url.pathname === '/api/learn/analytics/csv' && request.method === 'GET') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const idx = await hfReadJson(repoId, token, 'learn/attempts/index.json');
    const attempts = Array.isArray(idx?.attempts) ? idx.attempts : [];
    const esc = (v) => `"${String(v ?? '').replace(/"/g, '""')}"`;
    const header = ['attemptId', 'learnerName', 'courseId', 'quizTitle', 'assessmentType', 'score', 'total', 'percentage', 'timeTakenSeconds', 'submittedAt'].join(',');
    const rows = attempts.map((a) =>
      [a.attemptId, a.learnerName || a.participantName, a.courseId, a.quizTitle, a.assessmentType || 'quiz', a.score, a.total, a.percentage, a.timeTakenSeconds || 0, a.submittedAt]
        .map(esc)
        .join(',')
    );
    return new Response([header, ...rows].join('\n'), {
      status: 200,
      headers: {
        'Content-Type': 'text/csv; charset=utf-8',
        'Content-Disposition': 'attachment; filename="cloudex-quiz-analytics.csv"',
        ...corsHeaders,
      },
    });
  }

  // Student Progress
  if (url.pathname === '/api/learn/progress' && request.method === 'GET') {
    if (!caller.authenticated || !caller.cloudexId) {
      return jsonResponse({ ok: true, progress: null });
    }
    const progress = await hfReadJson(repoId, token, `learn/progress/${safeSlug(caller.cloudexId)}.json`);
    return jsonResponse({ ok: true, progress });
  }

  if (url.pathname === '/api/learn/progress' && request.method === 'POST') {
    if (!caller.authenticated || !caller.cloudexId) {
      return jsonResponse({ ok: false, error: 'Authentication required' }, 401);
    }
    const body = await request.json().catch(() => null);
    if (!body || typeof body !== 'object') {
      return jsonResponse({ ok: false, error: 'Invalid progress payload' }, 400);
    }
    const payload = { ...body, uid: caller.cloudexId, updatedAt: new Date().toISOString() };
    await hfCommitFile(
      repoId,
      token,
      `learn/progress/${safeSlug(caller.cloudexId)}.json`,
      JSON.stringify(payload, null, 2),
      `Sync learner progress ${caller.cloudexId}`
    );
    return jsonResponse({ ok: true, progress: payload });
  }

  // Storage Management
  if (url.pathname === '/api/learn/storage' && request.method === 'GET') {
    const gate = await requireRole(['admin']);
    if (!gate.ok) return gate.res;
    const [coursesTree, pkgTree, sharesTree, attemptsTree] = await Promise.all([
      hfListTree(repoId, token, 'learn/courses'),
      hfListTree(repoId, token, 'learn/packages'),
      hfListTree(repoId, token, 'learn/shared_quizzes'),
      hfListTree(repoId, token, 'learn/attempts/records'),
    ]);
    const sumSize = (arr) => (Array.isArray(arr) ? arr.reduce((s, f) => s + Number(f.size || 0), 0) : 0);
    return jsonResponse({
      ok: true,
      buckets: [
        { folder: 'learn/courses', files: coursesTree.length, bytes: sumSize(coursesTree) },
        { folder: 'learn/packages', files: pkgTree.length, bytes: sumSize(pkgTree) },
        { folder: 'learn/shared_quizzes', files: sharesTree.length, bytes: sumSize(sharesTree) },
        { folder: 'learn/attempts/records', files: attemptsTree.length, bytes: sumSize(attemptsTree) },
      ],
    });
  }

  // Course Version History (List & Restore)
  if (url.pathname === '/api/learn/course/versions' && request.method === 'GET') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const id = safeSlug(url.searchParams.get('id'));
    if (!id) return jsonResponse({ ok: false, error: 'Missing course id' }, 400);
    const vDoc = (await hfReadJson(repoId, token, `learn/course_versions/${id}.json`)) || { versions: [] };
    const list = (Array.isArray(vDoc.versions) ? vDoc.versions : []).map(({ snapshot, ...meta }) => ({
      ...meta,
      chapterCount: Array.isArray(snapshot?.chapters) ? snapshot.chapters.length : 0,
    }));
    return jsonResponse({ ok: true, versions: list });
  }

  if (url.pathname === '/api/learn/course/restore' && request.method === 'POST') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const body = await request.json().catch(() => null);
    const courseId = safeSlug(body?.courseId);
    const versionId = String(body?.versionId || '').trim();
    if (!courseId || !versionId) return jsonResponse({ ok: false, error: 'Missing courseId or versionId' }, 400);
    const vDoc = (await hfReadJson(repoId, token, `learn/course_versions/${courseId}.json`)) || { versions: [] };
    const match = (vDoc.versions || []).find((v) => v.versionId === versionId);
    if (!match?.snapshot) return jsonResponse({ ok: false, error: 'Version snapshot not found' }, 404);
    const restored = { ...match.snapshot, id: courseId, updatedAt: new Date().toISOString() };
    await hfCommitFile(
      repoId,
      token,
      `learn/courses/${courseId}.json`,
      JSON.stringify(restored, null, 2),
      `Restore course ${courseId} to ${versionId}`
    );
    await recordAudit('course_restored', courseId, 'success', `Restored version ${versionId}`);
    return jsonResponse({ ok: true, course: restored });
  }

  // Centralized Question Bank (Reusable across Quizzes & Assignments)
  if (url.pathname === '/api/learn/question-bank' && request.method === 'GET') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const doc = (await hfReadJson(repoId, token, 'learn/question_bank/index.json')) || { questions: [] };
    return jsonResponse({ ok: true, questions: Array.isArray(doc.questions) ? doc.questions : [] });
  }

  if (url.pathname === '/api/learn/question-bank' && request.method === 'POST') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const body = await request.json().catch(() => null);
    if (!body || typeof body !== 'object') return jsonResponse({ ok: false, error: 'Invalid question payload' }, 400);
    const now = new Date().toISOString();
    const doc = (await hfReadJson(repoId, token, 'learn/question_bank/index.json')) || { questions: [] };
    const list = Array.isArray(doc.questions) ? [...doc.questions] : [];
    const qId = safeSlug(body.id) || `qb_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`;
    const existingIdx = list.findIndex((q) => q.id === qId);
    const prevRev = existingIdx >= 0 ? Number(list[existingIdx].revision || 1) : 0;
    const item = {
      id: qId,
      type: String(body.type || 'multiple_choice'),
      subject: String(body.subject || 'General').slice(0, 80),
      courseCode: String(body.courseCode || '').toUpperCase().slice(0, 40),
      chapter: String(body.chapter || '').slice(0, 80),
      difficulty: String(body.difficulty || 'medium'),
      marks: Number(body.marks || body.points || 10),
      tags: Array.isArray(body.tags) ? body.tags.map((t) => String(t).trim()).filter(Boolean) : [],
      questionText: body.questionText || { en: '', ms: '' },
      options: Array.isArray(body.options) ? body.options : [],
      correctIndex: typeof body.correctIndex === 'number' ? body.correctIndex : 0,
      correctAnswer: body.correctAnswer ?? null,
      explanation: body.explanation || { en: '', ms: '' },
      hint: body.hint || '',
      imageUrl: String(body.imageUrl || ''),
      status: String(body.status || 'active'),
      author: existingIdx >= 0 ? list[existingIdx].author : (caller.email || caller.cloudexId || 'lecturer'),
      revision: prevRev + 1,
      updatedAt: now,
    };
    if (existingIdx >= 0) list[existingIdx] = item;
    else list.unshift(item);
    await hfCommitFile(
      repoId,
      token,
      'learn/question_bank/index.json',
      JSON.stringify({ updatedAt: now, questions: list }, null, 2),
      `Save question bank item ${qId}`
    );
    await recordAudit('question_bank_saved', qId, 'success', `Type: ${item.type}, Rev: ${item.revision}`);
    return jsonResponse({ ok: true, question: item });
  }

  if (url.pathname === '/api/learn/question-bank' && request.method === 'DELETE') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const id = safeSlug(url.searchParams.get('id'));
    if (!id) return jsonResponse({ ok: false, error: 'Missing question id' }, 400);
    const doc = (await hfReadJson(repoId, token, 'learn/question_bank/index.json')) || { questions: [] };
    const list = (Array.isArray(doc.questions) ? doc.questions : []).filter((q) => q.id !== id);
    await hfCommitFile(
      repoId,
      token,
      'learn/question_bank/index.json',
      JSON.stringify({ updatedAt: new Date().toISOString(), questions: list }, null, 2),
      `Delete question bank item ${id}`
    );
    await recordAudit('question_bank_deleted', id, 'success');
    return jsonResponse({ ok: true });
  }

  // Quiz Assignment System
  if (url.pathname === '/api/learn/assignments' && request.method === 'GET') {
    const role = await resolveCallerRole();
    const doc = (await hfReadJson(repoId, token, 'learn/assignments/index.json')) || { assignments: [] };
    const all = Array.isArray(doc.assignments) ? doc.assignments : [];
    const visible = (role === 'instructor' || role === 'admin')
      ? all
      : all.filter((a) => ['open', 'published', 'scheduled', 'closed'].includes(a.status));
    return jsonResponse({ ok: true, assignments: visible });
  }

  if (url.pathname === '/api/learn/assignments' && request.method === 'POST') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const body = await request.json().catch(() => null);
    if (!body || !String(body.title || '').trim()) {
      return jsonResponse({ ok: false, error: 'Assignment title is required' }, 400);
    }
    const now = new Date().toISOString();
    const doc = (await hfReadJson(repoId, token, 'learn/assignments/index.json')) || { assignments: [] };
    const list = Array.isArray(doc.assignments) ? [...doc.assignments] : [];
    const asgId = safeSlug(body.id) || `asg_${Date.now().toString(36)}`;
    const record = {
      id: asgId,
      title: String(body.title).trim().slice(0, 140),
      description: String(body.description || '').trim().slice(0, 400),
      courseId: String(body.courseId || ''),
      courseTitle: String(body.courseTitle || 'General'),
      quizTitle: String(body.quizTitle || body.title),
      questions: Array.isArray(body.questions) ? body.questions : [],
      startAt: body.startAt || now,
      dueAt: body.dueAt || null,
      timeLimitMinutes: Number(body.timeLimitMinutes || 0),
      attemptLimit: Number(body.attemptLimit || 1),
      passingMarks: Number(body.passingMarks || 50),
      shuffleQuestions: body.shuffleQuestions !== false,
      shuffleOptions: body.shuffleOptions !== false,
      showExplanations: body.showExplanations !== false,
      status: String(body.status || 'open'),
      lecturerName: caller.email || caller.cloudexId || 'Lecturer',
      updatedAt: now,
    };
    const pos = list.findIndex((a) => a.id === asgId);
    if (pos >= 0) list[pos] = record;
    else list.unshift(record);
    await hfCommitFile(
      repoId,
      token,
      'learn/assignments/index.json',
      JSON.stringify({ updatedAt: now, assignments: list }, null, 2),
      `Save assignment ${asgId}`
    );
    await recordAudit('assignment_saved', asgId, 'success', `Title: ${record.title}`);
    if (record.status === 'open' || record.status === 'published') {
      await pushNotification({
        audience: 'all',
        type: 'new_assignment',
        title: 'New Quiz Assignment',
        message: `${record.title} (${record.courseTitle})${record.dueAt ? ' - Due ' + record.dueAt.slice(0, 10) : ''}`,
        linkTab: 'assignments',
      });
    }
    return jsonResponse({ ok: true, assignment: record });
  }

  if (url.pathname === '/api/learn/assignments' && request.method === 'DELETE') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const id = safeSlug(url.searchParams.get('id'));
    if (!id) return jsonResponse({ ok: false, error: 'Missing assignment id' }, 400);
    const doc = (await hfReadJson(repoId, token, 'learn/assignments/index.json')) || { assignments: [] };
    const list = (Array.isArray(doc.assignments) ? doc.assignments : []).filter((a) => a.id !== id);
    await hfCommitFile(
      repoId,
      token,
      'learn/assignments/index.json',
      JSON.stringify({ updatedAt: new Date().toISOString(), assignments: list }, null, 2),
      `Delete assignment ${id}`
    );
    await recordAudit('assignment_deleted', id, 'success');
    return jsonResponse({ ok: true });
  }

  // Centralized Media Library (HF Dataset metadata registry)
  if (url.pathname === '/api/learn/media' && request.method === 'GET') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const doc = (await hfReadJson(repoId, token, 'learn/media/index.json')) || { media: [] };
    return jsonResponse({ ok: true, media: Array.isArray(doc.media) ? doc.media : [] });
  }

  if (url.pathname === '/api/learn/media' && request.method === 'POST') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const body = await request.json().catch(() => null);
    if (!body || !String(body.name || '').trim() || !String(body.url || '').trim()) {
      return jsonResponse({ ok: false, error: 'Media name and URL/data are required' }, 400);
    }
    const now = new Date().toISOString();
    const doc = (await hfReadJson(repoId, token, 'learn/media/index.json')) || { media: [] };
    const list = Array.isArray(doc.media) ? [...doc.media] : [];
    const mId = safeSlug(body.id) || `med_${Date.now().toString(36)}`;
    const item = {
      id: mId,
      name: String(body.name).trim().slice(0, 120),
      category: String(body.category || 'General').slice(0, 60),
      mediaType: String(body.mediaType || 'image'),
      url: String(body.url),
      mimeType: String(body.mimeType || ''),
      fileSizeBytes: Number(body.fileSizeBytes || 0),
      durationSeconds: Number(body.durationSeconds || 0),
      tags: Array.isArray(body.tags) ? body.tags : [],
      uploadedBy: caller.email || caller.cloudexId || 'lecturer',
      updatedAt: now,
    };
    const pos = list.findIndex((m) => m.id === mId);
    if (pos >= 0) list[pos] = item;
    else list.unshift(item);
    await hfCommitFile(
      repoId,
      token,
      'learn/media/index.json',
      JSON.stringify({ updatedAt: now, media: list }, null, 2),
      `Save media asset ${mId}`
    );
    await recordAudit('media_saved', mId, 'success', `${item.mediaType}: ${item.name}`);
    return jsonResponse({ ok: true, media: item });
  }

  if (url.pathname === '/api/learn/media' && request.method === 'DELETE') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const id = safeSlug(url.searchParams.get('id'));
    if (!id) return jsonResponse({ ok: false, error: 'Missing media id' }, 400);
    const doc = (await hfReadJson(repoId, token, 'learn/media/index.json')) || { media: [] };
    const list = (Array.isArray(doc.media) ? doc.media : []).filter((m) => m.id !== id);
    await hfCommitFile(
      repoId,
      token,
      'learn/media/index.json',
      JSON.stringify({ updatedAt: new Date().toISOString(), media: list }, null, 2),
      `Delete media asset ${id}`
    );
    await recordAudit('media_deleted', id, 'success');
    return jsonResponse({ ok: true });
  }

  // Notification Centre
  if (url.pathname === '/api/learn/notifications' && request.method === 'GET') {
    const doc = (await hfReadJson(repoId, token, 'learn/notifications/index.json')) || { items: [] };
    const all = Array.isArray(doc.items) ? doc.items : [];
    const uid = caller.authenticated ? (caller.cloudexId || '') : '';
    const filtered = all.filter((n) => n.audience === 'all' || (uid && n.targetUid === uid));
    return jsonResponse({ ok: true, notifications: filtered.slice(0, 50) });
  }

  // Admin: User Suspend / Restore
  if (url.pathname === '/api/learn/users/status' && request.method === 'POST') {
    const gate = await requireRole(['admin']);
    if (!gate.ok) return gate.res;
    const body = await request.json().catch(() => null);
    const targetUid = String(body?.uid || '').trim();
    const status = body?.status === 'suspended' ? 'suspended' : 'active';
    if (!targetUid) return jsonResponse({ ok: false, error: 'Missing uid' }, 400);
    const rolesDoc = (await hfReadJson(repoId, token, 'learn/users/roles.json')) || { users: {} };
    const usersMap = rolesDoc.users || {};
    if (!usersMap[targetUid]) return jsonResponse({ ok: false, error: 'User not found' }, 404);
    usersMap[targetUid] = { ...usersMap[targetUid], accountStatus: status, updatedAt: new Date().toISOString() };
    await hfCommitFile(
      repoId,
      token,
      'learn/users/roles.json',
      JSON.stringify({ users: usersMap }, null, 2),
      `Set account status ${status} for ${targetUid}`
    );
    await recordAudit('user_status_changed', targetUid, 'success', `Account status set to ${status}`);
    return jsonResponse({ ok: true, user: usersMap[targetUid] });
  }

  // Admin: Audit Logs & Live System Health
  if (url.pathname === '/api/learn/audit' && request.method === 'GET') {
    const gate = await requireRole(['admin']);
    if (!gate.ok) return gate.res;
    const doc = (await hfReadJson(repoId, token, 'learn/audit/logs.json')) || { logs: [] };
    return jsonResponse({ ok: true, logs: Array.isArray(doc.logs) ? doc.logs : [] });
  }

  if (url.pathname === '/api/learn/system-health' && request.method === 'GET') {
    const gate = await requireRole(['admin']);
    if (!gate.ok) return gate.res;
    const [rolesDoc, reqDoc, cDoc, aDoc, qbDoc, asgDoc, medDoc, audDoc] = await Promise.all([
      hfReadJson(repoId, token, 'learn/users/roles.json'),
      hfReadJson(repoId, token, 'learn/users/role_requests.json'),
      hfReadJson(repoId, token, 'learn/index.json'),
      hfReadJson(repoId, token, 'learn/attempts/index.json'),
      hfReadJson(repoId, token, 'learn/question_bank/index.json'),
      hfReadJson(repoId, token, 'learn/assignments/index.json'),
      hfReadJson(repoId, token, 'learn/media/index.json'),
      hfReadJson(repoId, token, 'learn/audit/logs.json'),
    ]);
    const users = Object.values(rolesDoc?.users || {});
    const reqs = Array.isArray(reqDoc?.requests) ? reqDoc.requests : [];
    const courses = Array.isArray(cDoc?.courses) ? cDoc.courses : [];
    const attempts = Array.isArray(aDoc?.attempts) ? aDoc.attempts : [];
    return jsonResponse({
      ok: true,
      health: {
        status: 'operational',
        runtime: 'Cloudflare Workers Edge',
        dataset: repoId,
        checkedAt: new Date().toISOString(),
        totalUsers: users.length,
        activeStudents: users.filter((u) => u.role === 'student' && u.accountStatus !== 'suspended').length,
        verifiedLecturers: users.filter((u) => u.role === 'instructor').length,
        pendingVerifications: reqs.filter((r) => r.status === 'pending').length,
        publishedCourses: courses.filter((c) => c.status !== 'draft' && c.status !== 'archived').length,
        draftCourses: courses.filter((c) => c.status === 'draft').length,
        totalAttempts: attempts.length,
        questionBankCount: Array.isArray(qbDoc?.questions) ? qbDoc.questions.length : 0,
        assignmentCount: Array.isArray(asgDoc?.assignments) ? asgDoc.assignments.length : 0,
        mediaCount: Array.isArray(medDoc?.media) ? medDoc.media.length : 0,
        auditLogCount: Array.isArray(audDoc?.logs) ? audDoc.logs.length : 0,
      },
    });
  }

  // Interactive Classroom & Live Polling Engine
  if (url.pathname === '/api/learn/classrooms' && request.method === 'GET') {
    const doc = (await hfReadJson(repoId, token, 'learn/classrooms/index.json')) || { sessions: [] };
    return jsonResponse({ ok: true, sessions: Array.isArray(doc.sessions) ? doc.sessions : [] });
  }

  if (url.pathname === '/api/learn/classroom/create' && request.method === 'POST') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const body = await request.json().catch(() => null);
    const title = String(body?.title || '').trim().slice(0, 140);
    if (!title) return jsonResponse({ ok: false, error: 'Session title is required' }, 400);
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    let suffix = '';
    for (let i = 0; i < 4; i++) suffix += chars[Math.floor(Math.random() * chars.length)];
    const code = 'CLS' + suffix;
    const now = new Date().toISOString();
    const session = {
      code,
      title,
      courseId: String(body?.courseId || ''),
      courseTitle: String(body?.courseTitle || 'General Class'),
      allowGuest: Boolean(body?.allowGuest),
      status: 'live',
      lecturerUid: caller.cloudexId || '',
      lecturerName: caller.email || caller.cloudexId || 'Verified Lecturer',
      activePoll: null,
      announcements: [],
      questions: [],
      participants: [],
      createdAt: now,
      updatedAt: now,
    };
    await hfCommitFile(
      repoId,
      token,
      `learn/classrooms/${code}.json`,
      JSON.stringify(session, null, 2),
      `Start live classroom ${code}`
    );
    const idx = (await hfReadJson(repoId, token, 'learn/classrooms/index.json')) || { sessions: [] };
    const list = Array.isArray(idx.sessions) ? [...idx.sessions] : [];
    list.unshift({
      code,
      title,
      courseTitle: session.courseTitle,
      lecturerName: session.lecturerName,
      status: 'live',
      createdAt: now,
    });
    await hfCommitFile(
      repoId,
      token,
      'learn/classrooms/index.json',
      JSON.stringify({ updatedAt: now, sessions: list.slice(0, 40) }, null, 2),
      `Index live classroom ${code}`
    );
    await recordAudit('classroom_started', code, 'success', title);
    await pushNotification({
      audience: 'all',
      type: 'live_class',
      title: 'Live Classroom Started',
      message: `${title} (${session.courseTitle}) - Join code: ${code}`,
      linkTab: 'classroom',
    });
    return jsonResponse({ ok: true, session });
  }

  if (url.pathname === '/api/learn/classroom' && request.method === 'GET') {
    const code = safeSlug(url.searchParams.get('code')).toUpperCase();
    if (!code) return jsonResponse({ ok: false, error: 'Missing classroom code' }, 400);
    const session = await hfReadJson(repoId, token, `learn/classrooms/${code}.json`);
    if (!session) return jsonResponse({ ok: false, error: 'Classroom session not found' }, 404);
    if (!caller.authenticated && !session.allowGuest) {
      return jsonResponse({ ok: false, error: 'Sign in required to join this classroom session' }, 401);
    }
    // Strip individual voter identities from anonymous polls before returning to clients
    const safeSession = JSON.parse(JSON.stringify(session));
    if (safeSession.activePoll && safeSession.activePoll.anonymous) {
      safeSession.activePoll.voterCount = Object.keys(safeSession.activePoll.votes || {}).length;
      const myKey = caller.cloudexId || '';
      safeSession.activePoll.myVote = myKey ? (safeSession.activePoll.votes || {})[myKey] ?? null : null;
      delete safeSession.activePoll.votes;
    }
    return jsonResponse({ ok: true, session: safeSession });
  }

  if (url.pathname === '/api/learn/classroom/action' && request.method === 'POST') {
    const body = await request.json().catch(() => null);
    const code = safeSlug(body?.code).toUpperCase();
    const action = String(body?.action || '').trim();
    if (!code || !action) return jsonResponse({ ok: false, error: 'Missing code or action' }, 400);

    const session = await hfReadJson(repoId, token, `learn/classrooms/${code}.json`);
    if (!session) return jsonResponse({ ok: false, error: 'Classroom session not found' }, 404);

    const role = await resolveCallerRole();
    const isHost = role === 'admin' || role === 'instructor';
    const now = new Date().toISOString();

    if (['launch_poll', 'reveal_poll', 'announcement', 'end_session'].includes(action)) {
      if (!isHost) return jsonResponse({ ok: false, error: 'Lecturer or Admin role required' }, 403);
    } else if (!caller.authenticated && !session.allowGuest) {
      return jsonResponse({ ok: false, error: 'Sign in required' }, 401);
    }

    if (action === 'launch_poll') {
      const prompt = String(body?.prompt || '').trim().slice(0, 260);
      const options = Array.isArray(body?.options)
        ? body.options.map((o) => String(o).trim()).filter(Boolean).slice(0, 6)
        : [];
      if (!prompt || options.length < 2) {
        return jsonResponse({ ok: false, error: 'Poll requires a prompt and at least 2 options' }, 400);
      }
      session.activePoll = {
        id: 'poll_' + Date.now().toString(36),
        prompt,
        options,
        correctIndex: typeof body?.correctIndex === 'number' ? body.correctIndex : -1,
        anonymous: body?.anonymous !== false,
        revealed: false,
        counts: options.map(() => 0),
        votes: {},
        createdAt: now,
      };
    } else if (action === 'vote_poll') {
      if (!session.activePoll) return jsonResponse({ ok: false, error: 'No active poll' }, 400);
      if (session.activePoll.revealed) return jsonResponse({ ok: false, error: 'Poll is already closed' }, 400);
      const optIdx = Number(body?.optionIndex);
      if (!Number.isInteger(optIdx) || optIdx < 0 || optIdx >= session.activePoll.options.length) {
        return jsonResponse({ ok: false, error: 'Invalid option' }, 400);
      }
      const voterKey = caller.cloudexId || String(body?.guestId || 'guest_' + Date.now());
      session.activePoll.votes = session.activePoll.votes || {};
      if (voterKey in session.activePoll.votes) {
        return jsonResponse({ ok: false, error: 'You already submitted a response for this poll' }, 409);
      }
      session.activePoll.votes[voterKey] = optIdx;
      session.activePoll.counts[optIdx] = (session.activePoll.counts[optIdx] || 0) + 1;
    } else if (action === 'reveal_poll') {
      if (session.activePoll) session.activePoll.revealed = true;
    } else if (action === 'announcement') {
      const text = String(body?.text || '').trim().slice(0, 300);
      if (!text) return jsonResponse({ ok: false, error: 'Announcement text is empty' }, 400);
      session.announcements = Array.isArray(session.announcements) ? session.announcements : [];
      session.announcements.unshift({ id: 'ann_' + Date.now().toString(36), text, author: caller.email || 'Lecturer', createdAt: now });
    } else if (action === 'ask_question') {
      const text = String(body?.text || '').trim().slice(0, 300);
      if (!text) return jsonResponse({ ok: false, error: 'Question text is empty' }, 400);
      session.questions = Array.isArray(session.questions) ? session.questions : [];
      session.questions.unshift({
        id: 'qa_' + Date.now().toString(36),
        text,
        author: caller.authenticated ? (caller.email?.split('@')[0] || 'Student') : 'Guest',
        createdAt: now,
      });
    } else if (action === 'end_session') {
      session.status = 'ended';
      const idx = (await hfReadJson(repoId, token, 'learn/classrooms/index.json')) || { sessions: [] };
      const list = (Array.isArray(idx.sessions) ? idx.sessions : []).map((s) =>
        s.code === code ? { ...s, status: 'ended' } : s
      );
      await hfCommitFile(
        repoId,
        token,
        'learn/classrooms/index.json',
        JSON.stringify({ updatedAt: now, sessions: list }, null, 2),
        `End live classroom ${code}`
      ).catch(() => null);
    }

    session.updatedAt = now;
    await hfCommitFile(
      repoId,
      token,
      `learn/classrooms/${code}.json`,
      JSON.stringify(session, null, 2),
      `Classroom ${code} action: ${action}`
    );
    return jsonResponse({ ok: true, session });
  }

  // Course Discussions & Q&A Community
  if (url.pathname === '/api/learn/discussions' && request.method === 'GET') {
    const doc = (await hfReadJson(repoId, token, 'learn/discussions/index.json')) || { threads: [] };
    return jsonResponse({ ok: true, threads: Array.isArray(doc.threads) ? doc.threads : [] });
  }

  if (url.pathname === '/api/learn/discussions' && request.method === 'POST') {
    if (!caller.authenticated) return jsonResponse({ ok: false, error: 'Sign in required to participate in discussions' }, 401);
    const body = await request.json().catch(() => null);
    const role = await resolveCallerRole();
    const isMod = role === 'instructor' || role === 'admin';
    const now = new Date().toISOString();
    const doc = (await hfReadJson(repoId, token, 'learn/discussions/index.json')) || { threads: [] };
    const threads = Array.isArray(doc.threads) ? [...doc.threads] : [];
    const action = String(body?.action || 'create_thread');

    if (action === 'create_thread') {
      const title = String(body?.title || '').trim().slice(0, 140);
      const message = String(body?.message || '').trim().slice(0, 800);
      if (!title || !message) return jsonResponse({ ok: false, error: 'Title and message are required' }, 400);
      threads.unshift({
        id: 'thr_' + Date.now().toString(36),
        courseId: String(body?.courseId || 'general'),
        courseTitle: String(body?.courseTitle || 'General'),
        title,
        message,
        authorName: caller.email?.split('@')[0] || 'Member',
        authorRole: role,
        pinned: false,
        closed: false,
        replies: [],
        createdAt: now,
      });
    } else if (action === 'reply') {
      const threadId = String(body?.threadId || '');
      const text = String(body?.text || '').trim().slice(0, 600);
      const thr = threads.find((t) => t.id === threadId);
      if (!thr) return jsonResponse({ ok: false, error: 'Discussion thread not found' }, 404);
      if (thr.closed && !isMod) return jsonResponse({ ok: false, error: 'This thread is closed' }, 403);
      if (!text) return jsonResponse({ ok: false, error: 'Reply text is required' }, 400);
      thr.replies = Array.isArray(thr.replies) ? thr.replies : [];
      thr.replies.push({
        id: 'rep_' + Date.now().toString(36),
        text,
        authorName: caller.email?.split('@')[0] || 'Member',
        authorRole: role,
        createdAt: now,
      });
    } else if (action === 'toggle_pin' || action === 'toggle_close') {
      if (!isMod) return jsonResponse({ ok: false, error: 'Lecturer or Admin role required' }, 403);
      const thr = threads.find((t) => t.id === String(body?.threadId || ''));
      if (!thr) return jsonResponse({ ok: false, error: 'Thread not found' }, 404);
      if (action === 'toggle_pin') thr.pinned = !thr.pinned;
      else thr.closed = !thr.closed;
    }

    threads.sort((a, b) => (b.pinned ? 1 : 0) - (a.pinned ? 1 : 0));
    await hfCommitFile(
      repoId,
      token,
      'learn/discussions/index.json',
      JSON.stringify({ updatedAt: now, threads: threads.slice(0, 150) }, null, 2),
      `Discussion action: ${action}`
    );
    return jsonResponse({ ok: true, threads });
  }

  if (url.pathname === '/api/learn/discussions' && request.method === 'DELETE') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const id = safeSlug(url.searchParams.get('id'));
    const doc = (await hfReadJson(repoId, token, 'learn/discussions/index.json')) || { threads: [] };
    const threads = (Array.isArray(doc.threads) ? doc.threads : []).filter((t) => t.id !== id);
    await hfCommitFile(
      repoId,
      token,
      'learn/discussions/index.json',
      JSON.stringify({ updatedAt: new Date().toISOString(), threads }, null, 2),
      `Delete discussion ${id}`
    );
    return jsonResponse({ ok: true });
  }

  // ── ADAPTIVE DIAGNOSTICS & LECTURER TARGETED QUIZZES ──────────────────────
  if (url.pathname === '/api/learn/student-diagnostics' && request.method === 'POST') {
    const body = await request.json().catch(() => null);
    if (!body || !body.courseId) {
      return jsonResponse({ ok: false, error: 'courseId is required' }, 400);
    }
    const courseSlug = safeSlug(body.courseId);
    const diagPath = `learn/diagnostics/course_${courseSlug}.json`;
    const doc = (await hfReadJson(repoId, token, diagPath)) || { reports: [] };
    const reports = Array.isArray(doc.reports) ? [...doc.reports] : [];
    const now = new Date().toISOString();
    const entry = {
      id: 'diag_' + Date.now().toString(36) + '_' + Math.random().toString(36).slice(2, 5),
      courseId: String(body.courseId),
      chapterId: String(body.chapterId || ''),
      questionType: String(body.questionType || 'weak_topic_check'),
      studentId: String(body.studentId || caller.cloudexId || 'anonymous'),
      studentEmail: String(body.studentEmail || caller.email || ''),
      weakSubtopics: Array.isArray(body.weakSubtopics)
        ? body.weakSubtopics.map((x) => String(x)).slice(0, 30)
        : [],
      confidenceRatings:
        body.confidenceRatings && typeof body.confidenceRatings === 'object'
          ? body.confidenceRatings
          : null,
      confidenceLevel:
        typeof body.confidenceLevel === 'number' ? body.confidenceLevel : null,
      confusionNote: String(body.confusionNote || '').slice(0, 600),
      peerReview:
        body.peerReview && typeof body.peerReview === 'object' ? body.peerReview : null,
      timestamp: now,
    };
    reports.unshift(entry);
    await hfCommitFile(
      repoId,
      token,
      diagPath,
      JSON.stringify({ courseId: String(body.courseId), updatedAt: now, reports: reports.slice(0, 500) }, null, 2),
      `Record student diagnostics for ${courseSlug}`
    );
    return jsonResponse({ ok: true, id: entry.id });
  }

  if (url.pathname === '/api/learn/lecturer/diagnostics' && request.method === 'GET') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const courseId = String(url.searchParams.get('courseId') || '').trim();
    if (!courseId) {
      return jsonResponse({ ok: false, error: 'courseId query parameter is required' }, 400);
    }
    const diagPath = `learn/diagnostics/course_${safeSlug(courseId)}.json`;
    const doc = (await hfReadJson(repoId, token, diagPath)) || { reports: [] };
    const reports = Array.isArray(doc.reports) ? doc.reports : [];

    // Aggregate per-subtopic struggle counts & student list for lecturer dashboard
    const bySubtopic = {};
    for (const rep of reports) {
      const weak = Array.isArray(rep.weakSubtopics) ? rep.weakSubtopics : [];
      for (const topic of weak) {
        const key = String(topic || '').trim();
        if (!key) continue;
        if (!bySubtopic[key]) {
          bySubtopic[key] = { subtopic: key, count: 0, students: [], notes: [] };
        }
        bySubtopic[key].count += 1;
        const stuKey = rep.studentEmail || rep.studentId || 'anonymous';
        if (!bySubtopic[key].students.includes(stuKey)) {
          bySubtopic[key].students.push(stuKey);
        }
        if (rep.confusionNote) {
          bySubtopic[key].notes.push({ student: stuKey, note: rep.confusionNote, at: rep.timestamp });
        }
      }
    }
    const subtopicSummary = Object.values(bySubtopic).sort((a, b) => b.count - a.count);
    return jsonResponse({
      ok: true,
      courseId,
      totalReports: reports.length,
      subtopicSummary,
      studentReports: reports.slice(0, 100),
    });
  }

  if (url.pathname === '/api/learn/lecturer/publish-quiz' && request.method === 'POST') {
    const gate = await requireRole(['instructor', 'admin']);
    if (!gate.ok) return gate.res;
    const body = await request.json().catch(() => null);
    if (!body || !body.title || !Array.isArray(body.questions) || body.questions.length === 0) {
      return jsonResponse({ ok: false, error: 'title and non-empty questions array are required' }, 400);
    }
    const visibility = body.visibility === 'targeted' ? 'targeted' : 'public';
    const targetStudentIds = Array.isArray(body.targetStudentIds)
      ? body.targetStudentIds.map((x) => String(x).trim()).filter(Boolean)
      : [];
    if (visibility === 'targeted' && targetStudentIds.length === 0) {
      return jsonResponse({ ok: false, error: 'targetStudentIds is required when visibility is targeted' }, 400);
    }

    const now = new Date().toISOString();
    const quizId = 'tqz_' + Date.now().toString(36) + '_' + Math.random().toString(36).slice(2, 5);
    const quizDoc = {
      id: quizId,
      courseId: String(body.courseId || ''),
      title: String(body.title).trim(),
      description: String(body.description || '').trim(),
      visibility,
      targetStudentIds,
      targetSubtopic: String(body.targetSubtopic || '').trim(),
      questions: body.questions,
      createdBy: caller.email || caller.cloudexId || 'lecturer',
      createdAt: now,
    };

    const idxPath = 'learn/targeted_quizzes/index.json';
    const idxDoc = (await hfReadJson(repoId, token, idxPath)) || { quizzes: [] };
    const quizzes = Array.isArray(idxDoc.quizzes) ? [...idxDoc.quizzes] : [];
    quizzes.unshift(quizDoc);
    await hfCommitFile(
      repoId,
      token,
      idxPath,
      JSON.stringify({ updatedAt: now, quizzes: quizzes.slice(0, 200) }, null, 2),
      `Publish ${visibility} quiz ${quizId}`
    );
    await recordAudit('publish_targeted_quiz', quizId, 'success', `${visibility} (${targetStudentIds.length} targets)`);
    return jsonResponse({ ok: true, quiz: quizDoc });
  }

  if (url.pathname === '/api/learn/targeted-quizzes' && request.method === 'GET') {
    const studentId = String(url.searchParams.get('studentId') || caller.cloudexId || '').trim().toLowerCase();
    const email = String(url.searchParams.get('email') || caller.email || '').trim().toLowerCase();
    const courseId = String(url.searchParams.get('courseId') || '').trim();
    const idxDoc = (await hfReadJson(repoId, token, 'learn/targeted_quizzes/index.json')) || { quizzes: [] };
    const all = Array.isArray(idxDoc.quizzes) ? idxDoc.quizzes : [];

    const visible = all.filter((q) => {
      if (courseId && q.courseId && q.courseId !== courseId) return false;
      if (q.visibility !== 'targeted') return true;
      const targets = Array.isArray(q.targetStudentIds) ? q.targetStudentIds : [];
      return targets.some((t) => {
        const nt = String(t || '').trim().toLowerCase();
        return (studentId && nt === studentId) || (email && nt === email);
      });
    });
    return jsonResponse({ ok: true, quizzes: visible });
  }

  // Dedicated Student Progress Sync stored in the isolated Learn dataset
  if (url.pathname === '/api/learn/progress' && request.method === 'GET') {
    const userId = safeSlug(url.searchParams.get('userId') || caller.cloudexId || '');
    if (!userId) {
      return jsonResponse({ ok: false, error: 'userId is required' }, 400);
    }
    const doc = await hfReadJson(repoId, token, `learn/progress/${userId}.json`);
    return jsonResponse({ ok: true, data: doc || null });
  }

  if (url.pathname === '/api/learn/progress' && request.method === 'POST') {
    const body = await request.json().catch(() => null);
    const userId = safeSlug(body?.userId || caller.cloudexId || '');
    if (!userId || !body?.state) {
      return jsonResponse({ ok: false, error: 'userId and state are required' }, 400);
    }
    const doc = {
      cloudexId: userId,
      updatedAt: String(body.updatedAt || new Date().toISOString()),
      state: body.state,
    };
    const ok = await hfCommitFile(
      repoId,
      token,
      `learn/progress/${userId}.json`,
      JSON.stringify(doc, null, 2),
      `Sync eLearning progress for ${userId}`
    );
    return jsonResponse({ ok: Boolean(ok), data: doc }, ok ? 200 : 500);
  }

  // Study Groups Workspace Sync (strictly eLearning only)
  const GROUPS_IDX_PATH = 'learn/study_groups/index.json';
  const loadGroupDoc = async (gid) =>
    await hfReadJson(repoId, token, `learn/study_groups/${safeSlug(gid)}.json`);
  const saveGroupDoc = async (group) => {
    const gid = safeSlug(group.id);
    group.id = gid;
    group.updatedAt = new Date().toISOString();
    await hfCommitFile(
      repoId,
      token,
      `learn/study_groups/${gid}.json`,
      JSON.stringify(group, null, 2),
      `Save study group ${gid}`
    );
    const idxDoc = (await hfReadJson(repoId, token, GROUPS_IDX_PATH)) || { groups: [] };
    const list = Array.isArray(idxDoc.groups) ? [...idxDoc.groups] : [];
    const meta = {
      id: gid,
      name: group.name,
      joinCode: String(group.joinCode || '').toUpperCase(),
      subjectCode: group.subjectCode || 'ALL',
      subjectTitle: group.subjectTitle || 'All Subjects',
      memberIds: Array.isArray(group.members) ? group.members.map((m) => m.userId) : [],
      updatedAt: group.updatedAt,
    };
    const pos = list.findIndex((x) => x.id === gid);
    if (pos >= 0) list[pos] = meta;
    else list.unshift(meta);
    await hfCommitFile(
      repoId,
      token,
      GROUPS_IDX_PATH,
      JSON.stringify({ updatedAt: group.updatedAt, groups: list }, null, 2),
      `Update study groups index (${gid})`
    );
    return group;
  };

  const getStudyGroupRole = (group, uid) => {
    if (!group || !uid) return null;
    if (String(group.creatorId || '') === uid) return 'owner';
    const member = (Array.isArray(group.members) ? group.members : []).find(
      (m) => String(m?.userId || '') === uid
    );
    if (!member) return null;
    return String(member.role || 'member');
  };

  const requireStudyCaller = () => {
    const uid = String(caller.cloudexId || '').trim();
    if (!caller.authenticated || !uid) {
      return { ok: false, res: jsonResponse({ ok: false, error: 'Authentication required' }, 401) };
    }
    return { ok: true, uid };
  };

  if (url.pathname === '/api/learn/study-groups' && request.method === 'GET') {
    const auth = requireStudyCaller();
    if (!auth.ok) return auth.res;
    const userId = auth.uid;
    const idxDoc = (await hfReadJson(repoId, token, GROUPS_IDX_PATH)) || { groups: [] };
    const metas = Array.isArray(idxDoc.groups) ? idxDoc.groups : [];
    const results = [];
    for (const meta of metas) {
      const mIds = Array.isArray(meta.memberIds) ? meta.memberIds : [];
      if (!mIds.includes(userId)) continue;
      const full = await loadGroupDoc(meta.id);
      if (full && getStudyGroupRole(full, userId)) results.push(full);
    }
    return jsonResponse({ ok: true, groups: results });
  }

  if (url.pathname === '/api/learn/study-groups/create' && request.method === 'POST') {
    const auth = requireStudyCaller();
    if (!auth.ok) return auth.res;
    const body = await request.json().catch(() => null);
    if (!body || !body.name) {
      return jsonResponse({ ok: false, error: 'Study group name is required' }, 400);
    }
    const now = new Date().toISOString();
    const gid = safeSlug(body.id || `grp_${Date.now().toString(36)}`);
    const creatorId = auth.uid;
    const creatorName = String(body.creatorName || 'Student').trim();
    const group = {
      id: gid,
      name: String(body.name).trim().slice(0, 80),
      joinCode: String(body.joinCode || `CLX${Math.floor(1000 + Math.random() * 8999)}`).toUpperCase(),
      subjectCode: String(body.subjectCode || 'ALL').trim(),
      subjectTitle: String(body.subjectTitle || 'All Subjects').trim(),
      description: String(body.description || '').trim().slice(0, 300),
      studyGoal: String(body.studyGoal || '').trim().slice(0, 140),
      creatorId,
      sharedCourseIds: Array.isArray(body.sharedCourseIds) ? body.sharedCourseIds : [],
      totalFocusMinutes: Number(body.totalFocusMinutes || 0),
      members: [{ userId: creatorId, displayName: creatorName, role: 'owner', xp: 0, focusMinutes: 0, quizzesCompleted: 0, joinedAt: now }],
      memberNames: [creatorName],
      posts: Array.isArray(body.posts) ? body.posts : [],
      createdAt: body.createdAt || now,
      updatedAt: now,
    };
    await saveGroupDoc(group);
    return jsonResponse({ ok: true, group });
  }

  if (url.pathname === '/api/learn/study-groups/join' && request.method === 'POST') {
    const auth = requireStudyCaller();
    if (!auth.ok) return auth.res;
    const body = await request.json().catch(() => null);
    const rawCode = String(body?.joinCode || '').trim().toUpperCase().replace(/[^A-Z0-9]/g, '');
    const userId = auth.uid;
    const displayName = String(body?.displayName || 'Student').trim();
    if (!rawCode) return jsonResponse({ ok: false, error: 'Join code is required' }, 400);

    const idxDoc = (await hfReadJson(repoId, token, GROUPS_IDX_PATH)) || { groups: [] };
    const meta = (idxDoc.groups || []).find(
      (g) => String(g.joinCode || '').toUpperCase().replace(/[^A-Z0-9]/g, '') === rawCode
    );
    if (!meta) {
      return jsonResponse({ ok: false, error: `No Study Group found for code ${rawCode}` }, 404);
    }
    const group = await loadGroupDoc(meta.id);
    if (!group) return jsonResponse({ ok: false, error: 'Study group record missing' }, 404);

    const members = Array.isArray(group.members) ? [...group.members] : [];
    if (!members.some((m) => m.userId === userId)) {
      members.push({
        userId,
        displayName,
        role: 'member',
        xp: 0,
        focusMinutes: 0,
        quizzesCompleted: 0,
        joinedAt: new Date().toISOString(),
      });
    }
    group.members = members;
    group.memberNames = members.map((m) => m.displayName);
    await saveGroupDoc(group);
    return jsonResponse({ ok: true, group });
  }

  if (url.pathname === '/api/learn/study-groups/post' && request.method === 'POST') {
    const auth = requireStudyCaller();
    if (!auth.ok) return auth.res;
    const body = await request.json().catch(() => null);
    const gid = safeSlug(body?.groupId);
    const group = gid ? await loadGroupDoc(gid) : null;
    if (!group) return jsonResponse({ ok: false, error: 'Study group not found' }, 404);
    const role = getStudyGroupRole(group, auth.uid);
    if (!role) return jsonResponse({ ok: false, error: 'Membership required' }, 403);
    const isMod = role === 'owner' || role === 'moderator';

    const action = String(body?.action || 'add');
    const posts = Array.isArray(group.posts) ? [...group.posts] : [];
    const now = new Date().toISOString();

    if (action === 'delete') {
      const target = posts.find((p) => p.id === body.postId);
      if (!target) return jsonResponse({ ok: false, error: 'Post not found' }, 404);
      if (!isMod && String(target.authorId || '') !== auth.uid) {
        return jsonResponse({ ok: false, error: 'Only the author or group moderators can delete this post' }, 403);
      }
      group.posts = posts.filter((p) => p.id !== body.postId);
    } else if (action === 'pin') {
      if (!isMod) {
        return jsonResponse({ ok: false, error: 'Only group owners or moderators can pin posts' }, 403);
      }
      group.posts = posts.map((p) => (p.id === body.postId ? { ...p, pinned: !p.pinned } : p));
    } else if (action === 'accept_answer') {
      const target = posts.find((p) => p.id === body.postId);
      if (!target) return jsonResponse({ ok: false, error: 'Post not found' }, 404);
      if (!isMod && String(target.authorId || '') !== auth.uid) {
        return jsonResponse({ ok: false, error: 'Only the question author or moderators can accept an answer' }, 403);
      }
      const replyId = String(body.replyId || '').trim();
      group.posts = posts.map((p) => {
        if (p.id !== body.postId) return p;
        const replies = (Array.isArray(p.replies) ? p.replies : []).map((r) => ({
          ...r,
          isAcceptedAnswer: r.id === replyId ? !r.isAcceptedAnswer : false,
        }));
        const resolved = replies.some((r) => r.isAcceptedAnswer);
        return { ...p, replies, resolved };
      });
    } else {
      const post = {
        id: String(body.postId || `pst_${Date.now().toString(36)}`),
        authorId: auth.uid,
        authorName: String(body.authorName || 'Student'),
        kind: String(body.kind || 'note'),
        chapterRef: String(body.chapterRef || '').trim().slice(0, 60),
        content: String(body.content || '').trim().slice(0, 1200),
        courseId: String(body.courseId || ''),
        courseTitle: String(body.courseTitle || ''),
        cloudGrantId: String(body.cloudGrantId || ''),
        resourceTitle: String(body.resourceTitle || '').trim().slice(0, 120),
        pinned: isMod && Boolean(body.pinned),
        resolved: false,
        createdAt: body.createdAt || now,
        replies: [],
      };
      if (post.content) posts.unshift(post);
      group.posts = posts.slice(0, 120);
    }
    await saveGroupDoc(group);
    return jsonResponse({ ok: true, group });
  }

  if (url.pathname === '/api/learn/study-groups/reply' && request.method === 'POST') {
    const auth = requireStudyCaller();
    if (!auth.ok) return auth.res;
    const body = await request.json().catch(() => null);
    const gid = safeSlug(body?.groupId);
    const group = gid ? await loadGroupDoc(gid) : null;
    if (!group) return jsonResponse({ ok: false, error: 'Study group not found' }, 404);
    if (!getStudyGroupRole(group, auth.uid)) {
      return jsonResponse({ ok: false, error: 'Membership required' }, 403);
    }

    const reply = {
      id: String(body.replyId || `rpl_${Date.now().toString(36)}`),
      authorId: auth.uid,
      authorName: String(body.authorName || 'Student'),
      content: String(body.content || '').trim().slice(0, 600),
      isAcceptedAnswer: false,
      createdAt: body.createdAt || new Date().toISOString(),
    };
    group.posts = (group.posts || []).map((p) => {
      if (p.id !== body.postId) return p;
      const replies = Array.isArray(p.replies) ? [...p.replies, reply] : [reply];
      return { ...p, replies };
    });
    await saveGroupDoc(group);
    return jsonResponse({ ok: true, group });
  }

  if (url.pathname === '/api/learn/study-groups/session' && request.method === 'POST') {
    const auth = requireStudyCaller();
    if (!auth.ok) return auth.res;
    const body = await request.json().catch(() => null);
    const gid = safeSlug(body?.groupId);
    const group = gid ? await loadGroupDoc(gid) : null;
    if (!group) return jsonResponse({ ok: false, error: 'Study group not found' }, 404);
    if (!getStudyGroupRole(group, auth.uid)) {
      return jsonResponse({ ok: false, error: 'Membership required' }, 403);
    }

    const userId = auth.uid;
    const displayName = String(body.displayName || 'Student');
    const minutes = Math.min(240, Math.max(1, Number(body.minutes || 0)));
    const xpEarned = Math.min(500, Math.max(0, Number(body.xpEarned || minutes * 2)));
    const quizzesDelta = Math.min(20, Math.max(0, Number(body.quizzesCompleted || 0)));

    group.members = (group.members || []).map((m) => {
      if (m.userId !== userId) return m;
      return {
        ...m,
        focusMinutes: Number(m.focusMinutes || 0) + minutes,
        xp: Number(m.xp || 0) + xpEarned,
        quizzesCompleted: Number(m.quizzesCompleted || 0) + quizzesDelta,
      };
    });
    group.totalFocusMinutes = Number(group.totalFocusMinutes || 0) + minutes;
    if (body.summaryPost) {
      group.posts = [
        {
          id: `pst_${Date.now().toString(36)}`,
          authorId: userId,
          authorName: displayName,
          kind: quizzesDelta > 0 ? 'quiz' : 'session',
          content: String(body.summaryPost).slice(0, 400),
          courseId: String(body.courseId || ''),
          courseTitle: String(body.courseTitle || ''),
          pinned: false,
          resolved: false,
          createdAt: new Date().toISOString(),
          replies: [],
        },
        ...(group.posts || []),
      ].slice(0, 120);
    }
    await saveGroupDoc(group);
    return jsonResponse({ ok: true, group });
  }

  if (url.pathname === '/api/learn/study-groups/update' && request.method === 'POST') {
    const auth = requireStudyCaller();
    if (!auth.ok) return auth.res;
    const body = await request.json().catch(() => null);
    const gid = safeSlug(body?.groupId);
    const group = gid ? await loadGroupDoc(gid) : null;
    if (!group) return jsonResponse({ ok: false, error: 'Study group not found' }, 404);
    const role = getStudyGroupRole(group, auth.uid);
    if (!role) return jsonResponse({ ok: false, error: 'Membership required' }, 403);
    const isMod = role === 'owner' || role === 'moderator';

    const wantsMetaEdit =
      typeof body.name === 'string' ||
      typeof body.description === 'string' ||
      typeof body.studyGoal === 'string';
    if (wantsMetaEdit && !isMod) {
      return jsonResponse({ ok: false, error: 'Only group owners or moderators can edit group details' }, 403);
    }
    if (typeof body.name === 'string' && body.name.trim()) group.name = body.name.trim().slice(0, 80);
    if (typeof body.description === 'string') group.description = body.description.trim().slice(0, 300);
    if (typeof body.studyGoal === 'string') group.studyGoal = body.studyGoal.trim().slice(0, 140);
    if (Array.isArray(body.sharedCourseIds)) group.sharedCourseIds = body.sharedCourseIds.map(String);
    await saveGroupDoc(group);
    return jsonResponse({ ok: true, group });
  }

  if (url.pathname === '/api/learn/study-groups/role' && request.method === 'POST') {
    const auth = requireStudyCaller();
    if (!auth.ok) return auth.res;
    const body = await request.json().catch(() => null);
    const gid = safeSlug(body?.groupId);
    const targetUserId = String(body?.targetUserId || '').trim();
    const nextRole = String(body?.role || '').trim();
    const group = gid ? await loadGroupDoc(gid) : null;
    if (!group) return jsonResponse({ ok: false, error: 'Study group not found' }, 404);
    if (getStudyGroupRole(group, auth.uid) !== 'owner') {
      return jsonResponse({ ok: false, error: 'Only the group owner can manage member roles' }, 403);
    }
    if (!targetUserId || targetUserId === group.creatorId) {
      return jsonResponse({ ok: false, error: 'Invalid target member' }, 400);
    }
    if (nextRole === 'remove') {
      group.members = (group.members || []).filter((m) => m.userId !== targetUserId);
    } else if (nextRole === 'moderator' || nextRole === 'member') {
      group.members = (group.members || []).map((m) =>
        m.userId === targetUserId ? { ...m, role: nextRole } : m
      );
    } else {
      return jsonResponse({ ok: false, error: 'Invalid role' }, 400);
    }
    group.memberNames = group.members.map((m) => m.displayName);
    await saveGroupDoc(group);
    return jsonResponse({ ok: true, group });
  }

  if (url.pathname === '/api/learn/study-groups/leave' && request.method === 'POST') {
    const auth = requireStudyCaller();
    if (!auth.ok) return auth.res;
    const body = await request.json().catch(() => null);
    const gid = safeSlug(body?.groupId);
    const userId = auth.uid;
    const group = gid ? await loadGroupDoc(gid) : null;
    if (!group) return jsonResponse({ ok: true });
    group.members = (group.members || []).filter((m) => m.userId !== userId);
    group.memberNames = group.members.map((m) => m.displayName);
    await saveGroupDoc(group);
    return jsonResponse({ ok: true });
  }

  if (url.pathname === '/api/learn/ai-teacher' && request.method === 'POST') {
    const body = await request.json().catch(() => null);
    const question = String(body?.question || '').trim().slice(0, 1200);
    if (!question) {
      return jsonResponse({ ok: false, error: 'Please enter a question for AI Teacher.' }, 400);
    }
    if (!env || !env.AI || typeof env.AI.run !== 'function') {
      return jsonResponse({ ok: false, error: 'Edge AI Teacher binding is unavailable on this gateway.' }, 503);
    }
    const lang = body?.lang === 'ms' ? 'ms' : 'en';
    const courseTitle = String(body?.courseTitle || 'CloudeX Learn').trim().slice(0, 140);
    const chapterTitle = String(body?.chapterTitle || '').trim().slice(0, 140);
    const subtopicTitle = String(body?.subtopicTitle || '').trim().slice(0, 140);
    const sourceContext = String(body?.sourceContext || '').trim().slice(0, 2200);

    const systemPrompt =
      lang === 'ms'
        ? [
            'Anda ialah Cikgu Pakar CloudeX Learn (Cloudearn) untuk pelajar kolej dan universiti Malaysia.',
            'Gunakan Bahasa Melayu akademik Malaysia yang semula jadi (kekalkan istilah teknikal bahasa Inggeris yang lazim seperti voltage, current, resistance, derivative, integration, loop, function). Elakkan kosa kata Indonesia.',
            'Formatkan semua ungkapan matematik menggunakan KaTeX dalam tanda $...$ atau $$...$$.',
            'Terangkan langkah demi langkah: konsep utama, pemilihan formula, penggantian nilai, pengiraan, dan kesilapan lazim peperiksaan. Jangan gunakan tanda sengkang panjang (em dash).',
          ].join(' ')
        : [
            'You are the CloudeX Learn (Cloudearn) Academic AI Teacher for college and university engineering, math, and science students.',
            'Write clear, accurate, step-by-step explanations.',
            'Format all mathematical equations using KaTeX delimiters $...$ or $$...$$.',
            'Structure worked solutions clearly: concept, formula selection, substitution, step-by-step calculation, units, and common exam mistakes. Do not use em dashes.',
          ].join(' ');

    const contextLines = [
      `Course: ${courseTitle}`,
      chapterTitle ? `Chapter: ${chapterTitle}` : '',
      subtopicTitle ? `Subtopic: ${subtopicTitle}` : '',
      sourceContext ? `Reference Context:\n${sourceContext}` : '',
      `Student Question: ${question}`,
    ].filter(Boolean);

    try {
      const aiRes = await env.AI.run('@cf/meta/llama-3.1-8b-instruct-fast', {
        messages: [
          { role: 'system', content: systemPrompt },
          { role: 'user', content: contextLines.join('\n\n') },
        ],
        max_tokens: 700,
        temperature: 0.25,
      });
      const answer = String(aiRes?.response || aiRes?.result?.response || '')
        .replace(/\u2014/g, ' - ')
        .trim();
      if (!answer) {
        return jsonResponse({ ok: false, error: 'AI Teacher returned an empty response. Please try again.' }, 502);
      }
      return jsonResponse({ ok: true, answer });
    } catch (err) {
      return jsonResponse(
        { ok: false, error: `AI Teacher request failed: ${String(err?.message || err).slice(0, 180)}` },
        502
      );
    }
  }

  return jsonResponse({ ok: false, error: 'Learn route not found' }, 404);
}

