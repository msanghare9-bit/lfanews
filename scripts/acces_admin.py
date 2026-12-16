"""Redonne l'accès au compte responsable : nouveau mot de passe temporaire."""
import json, os
import google.auth.transport.requests
from google.oauth2 import service_account
import requests

sa = json.loads(os.environ["FIREBASE_SA"])
projet = sa["project_id"]
nouveau = os.environ["NOUVEAU_MDP"]
cred = service_account.Credentials.from_service_account_info(
    sa, scopes=["https://www.googleapis.com/auth/cloud-platform"])
cred.refresh(google.auth.transport.requests.Request())
H = {"Authorization": "Bearer " + cred.token}

l = requests.post(f"https://identitytoolkit.googleapis.com/v1/projects/{projet}/accounts:lookup",
                  headers=H, json={"email": ["admin@lfanews.com"]}, timeout=60)
for u in l.json().get("users", []):
    print("compte :", u.get("email"))
    s = requests.post(f"https://identitytoolkit.googleapis.com/v1/projects/{projet}/accounts:update",
                      headers=H, json={"localId": u["localId"], "password": nouveau}, timeout=60)
    print("nouveau mot de passe :", s.status_code, s.text[:120].replace("\n", " "))
