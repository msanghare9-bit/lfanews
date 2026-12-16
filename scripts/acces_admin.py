"""Retrouve le compte responsable et lui envoie un e-mail de réinitialisation du mot de passe."""
import json, os, sys
import google.auth.transport.requests
from google.oauth2 import service_account
import requests

sa = json.loads(os.environ["FIREBASE_SA"])
projet = sa["project_id"]
cred = service_account.Credentials.from_service_account_info(
    sa, scopes=["https://www.googleapis.com/auth/cloud-platform"])
cred.refresh(google.auth.transport.requests.Request())
H = {"Authorization": "Bearer " + cred.token}

q = {"structuredQuery": {"from": [{"collectionId": "editeurs"}],
     "where": {"fieldFilter": {"field": {"fieldPath": "role"}, "op": "EQUAL", "value": {"stringValue": "admin"}}}}}
r = requests.post(f"https://firestore.googleapis.com/v1/projects/{projet}/databases/(default)/documents:runQuery",
                  headers=H, json=q, timeout=60)
print("firestore", r.status_code)
uids = [x["document"]["name"].split("/")[-1] for x in r.json() if "document" in x]
print("responsables :", len(uids))
if not uids:
    sys.exit("Aucun document editeurs avec role=admin.")
l = requests.post(f"https://identitytoolkit.googleapis.com/v1/projects/{projet}/accounts:lookup",
                  headers=H, json={"localId": uids}, timeout=60)
print("lookup", l.status_code)
cle = json.load(open("google-services.json"))["client"][0]["api_key"][0]["current_key"]
for u in l.json().get("users", []):
    email = u.get("email", "")
    print("compte :", email, "| dernière connexion :", u.get("lastLoginAt"))
    if "@" in email and not email.endswith("@lfanews.com"):
        s = requests.post(f"https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key={cle}",
                          json={"requestType": "PASSWORD_RESET", "email": email}, timeout=60)
        print("e-mail de réinitialisation :", s.status_code, s.text[:150].replace("\n", " "))
