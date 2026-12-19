const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { defineSecret } = require("firebase-functions/params");
const admin = require("firebase-admin");
const cloudinary = require("cloudinary").v2;

if (!admin.apps.length) {
  admin.initializeApp();
}

const CLOUDINARY_API_KEY = defineSecret("CLOUDINARY_API_KEY");
const CLOUDINARY_API_SECRET = defineSecret("CLOUDINARY_API_SECRET");
const CLOUD_NAME = "ideqspgt";

exports.deleteProject = onCall(
  {
    region: "asia-south1",
    secrets: [CLOUDINARY_API_KEY, CLOUDINARY_API_SECRET],
  },
  async (request) => {
    console.log("[deleteProject] Function invoked. Request auth:", request.auth ? request.auth.uid : "NO_AUTH");

    // 1. Auth check
    if (!request.auth) {
      console.error("[deleteProject] Unauthenticated request.");
      throw new HttpsError("unauthenticated", "User must be authenticated.");
    }
    const uid = request.auth.uid;

    // 2. Project ID check
    const projectId = request.data && request.data.projectId;
    console.log(`[deleteProject] Target projectId received: '${projectId}' for uid: '${uid}'`);

    if (!projectId || typeof projectId !== "string") {
      console.error("[deleteProject] Invalid or missing projectId:", projectId);
      throw new HttpsError("invalid-argument", "Project ID is required.");
    }

    const db = admin.firestore();
    const projectRef = db.collection("projects").doc(projectId);

    // 3. Ownership check
    let snap;
    try {
      console.log(`[deleteProject] Fetching project doc 'projects/${projectId}' from Firestore...`);
      snap = await projectRef.get();
    } catch (err) {
      console.error("[deleteProject] Error fetching project document:", err);
      throw new HttpsError("internal", "Failed to verify project ownership.");
    }

    if (!snap.exists) {
      console.log(`[deleteProject] Project doc '${projectId}' does not exist in Firestore. Returning ok.`);
      return { ok: true };
    }

    const projectData = snap.data();
    console.log(`[deleteProject] Firestore doc data - Owner: ${projectData.ownerUid}, Name: ${projectData.name}`);
    if (projectData.ownerUid !== uid) {
      console.error(`[deleteProject] Ownership mismatch! Owner=${projectData.ownerUid}, Requestor=${uid}`);
      throw new HttpsError("permission-denied", "You do not have permission to delete this project.");
    }

    // 4. Cloudinary resources delete
    const prefix = `bugsday/${uid}/${projectId}/`;
    const folder = `bugsday/${uid}/${projectId}`;
    console.log(`[deleteProject] Cloudinary prefix to delete: '${prefix}'`);
    console.log(`[deleteProject] Cloudinary folder to delete: '${folder}'`);

    try {
      cloudinary.config({
        cloud_name: CLOUD_NAME,
        api_key: CLOUDINARY_API_KEY.value(),
        api_secret: CLOUDINARY_API_SECRET.value(),
      });

      console.log(`[deleteProject] Executing delete_resources_by_prefix('${prefix}')...`);
      const deleteRes = await cloudinary.api.delete_resources_by_prefix(prefix, {
        resource_type: "image",
        type: "upload",
        invalidate: true,
      });

      console.log("[deleteProject] Cloudinary delete_resources_by_prefix FULL RESPONSE:", JSON.stringify(deleteRes));

      const deletedKeys = Object.keys(deleteRes.deleted || {});
      console.log(`[deleteProject] Cloudinary deleted resources count: ${deletedKeys.length}, keys:`, JSON.stringify(deletedKeys));

      // Attempt folder deletion
      try {
        const folderRes = await cloudinary.api.delete_folder(folder);
        console.log("[deleteProject] Cloudinary delete_folder RESPONSE:", JSON.stringify(folderRes));
      } catch (folderErr) {
        console.warn("[deleteProject] Cloudinary delete_folder warning (non-fatal):", folderErr.message || folderErr);
      }

    } catch (cErr) {
      console.error("[deleteProject] Cloudinary deletion error details:", cErr);
      throw new HttpsError("internal", "Cloudinary image cleanup failed. Please try again.");
    }

    // 5. Firestore recursive delete
    try {
      console.log(`[deleteProject] Starting Firestore recursive delete for project ${projectId}...`);
      await db.recursiveDelete(projectRef);
      console.log(`[deleteProject] Successfully deleted Firestore project ${projectId} and all subcollections.`);
    } catch (fErr) {
      console.error("[deleteProject] Error in recursiveDelete:", fErr);
      throw new HttpsError("internal", "Firestore database cleanup failed. Please try again.");
    }

    console.log(`[deleteProject] Successfully deleted project ${projectId} in Cloudinary and Firestore!`);
    return { ok: true };
  }
);
