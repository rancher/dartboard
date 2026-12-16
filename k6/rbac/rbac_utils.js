import { check, fail } from 'k6';
import http from 'k6/http';

/*
  Username defaults to "test-user" and password defaults to "useruseruser" if not set
*/
export function createUser(baseUrl, cookies, displayName, description = `Dartboard ${displayName}`, userName = "test-user", password = "useruseruser") {
  const res = http.post(`${baseUrl}/v3/users`,
    JSON.stringify({
      "type": "user",
      "name": displayName,
      "description": description,
      "enabled": true,
      "mustChangePassword": false,
      "password": password,
      "username": `${userName}`
    }),
    { 
      headers: { accept: "application/json", "content-type": "application/json" },
      cookies: cookies,
      tags: { name: "POST v3/users" }
    }
  )

  check(res, {
    '/v3/users returns status 201': (r) => r.status === 201,
  })

  return res
}

export function getUserById(baseUrl, cookies, userId) {
  let res = http.get(`${baseUrl}/v3/users?id=${userId}`, { cookies: cookies, tags: { name: "GET v3/users" } })

  let checkOK = check(res, {
    '/v1/management.cattle.io.users returns status 200': (r) => r.status === 200 || r.status === 204,
  })

  let userData = JSON.parse(res.body)["data"]

  if (!checkOK || userData.length !== 1) {
    fail("Status check failed or did not receive User data")
  }

  return res
}

export function listUsers(baseUrl, cookies) {
  let res = http.get(`${baseUrl}/v3/users`, { cookies: cookies, tags: { name: "GET v3/users" } })

  let checkOK = check(res, {
    '/v1/management.cattle.io.users returns status 200': (r) => r.status === 200 || r.status === 204,
  })

  let usersData = JSON.parse(res.body)["data"]

  if (!checkOK || usersData === undefined || usersData.length == 0) {
    fail("Status check failed or did not receive list of Users data")
  }

  return { res: res, usersData: usersData }
}

export function listRoleTemplates(baseUrl, cookies) {
  let res = http.get(`${baseUrl}/v1/management.cattle.io.roletemplates`, { cookies: cookies, tags: { name: "GET v1/management.cattle.io.roletemplates" } })

  let checkOK = check(res, {
    '/v1/management.cattle.io.roletemplates returns status 200': (r) => r.status === 200 || r.status === 204,
  })

  let templatesData = JSON.parse(res.body)["data"]

  if (!checkOK || templatesData === undefined) {
    fail("Status check failed or did not receive list of RoleTemplates data")
  }

  return res
}

export function listRoles(baseUrl, cookies) {
  let res = http.get(`${baseUrl}/v1/rbac.authorization.k8s.io.roles`, { cookies: cookies, tags: { name: "GET v1/rbac.authorization.k8s.io.roles" } })

  let checkOK = check(res, {
    '/v1/rbac.authorization.k8s.io.roles returns status 200': (r) => r.status === 200 || r.status === 204,
  })

  let rolesData = JSON.parse(res.body)["data"]

  if (!checkOK || rolesData === undefined || rolesData.length == 0) {
    fail("Status check failed or did not receive expected Roles data")
  }

  return res
}

export function listClusterRoles(baseUrl, cookies) {
  let res = http.get(`${baseUrl}/v1/rbac.authorization.k8s.io.clusterroles`, { cookies: cookies, tags: { name: "GET v1/rbac.authorization.k8s.io.clusterroles" } })

  let checkOK = check(res, {
    '/v1/rbac.authorization.k8s.io.clusterroles returns status 200': (r) => r.status === 200 || r.status === 204,
  })

  let rolesData = JSON.parse(res.body)["data"]

  if (!checkOK || rolesData === undefined || rolesData.length == 0) {
    fail("Status check failed or did not receive list of ClusterRoles data")
  }

  return res
}

export function listRoleBindings(baseUrl, cookies) {
  let res = http.get(`${baseUrl}/v1/rbac.authorization.k8s.io.rolebindings`, { cookies: cookies, tags: { name: "GET v1/rbac.authorization.k8s.io.rolebindings" } })

  let checkOK = check(res, {
    '/v1/rbac.authorization.k8s.io.rolebindings returns status 200': (r) => r.status === 200 || r.status === 204,
  })

  let bindingsData = JSON.parse(res.body)["data"]

  if (!checkOK || bindingsData === undefined || bindingsData.length == 0) {
    fail("Status check failed or did not receive list of RoleBindings data")
  }

  return res
}

export function listClusterRoleBindings(baseUrl, cookies) {
  let res = http.get(`${baseUrl}/v1/rbac.authorization.k8s.io.clusterrolebindings`, { cookies: cookies, tags: { name: "GET v1/rbac.authorization.k8s.io.clusterrolebindings" } })

  let checkOK = check(res, {
    '/v1/rbac.authorization.k8s.io.clusterrolebindings returns status 200': (r) => r.status === 200 || r.status === 204,
  })

  let bindingsData = JSON.parse(res.body)["data"]

  if (!checkOK || bindingsData === undefined || bindingsData.length == 0) {
    fail("Status check failed or did not receive list of ClusterRoleBindings data")
  }

  return res
}

export function listCRTBs(baseUrl, cookies) {
  let res = http.get(`${baseUrl}/v1/management.cattle.io.clusterroletemplatebindings`, { cookies: cookies, tags: { name: "GET v1/management.cattle.io.clusterroletemplatebindings" } })

  let checkOK = check(res, {
    '/v1/management.cattle.io.clusterroletemplatebindings returns status 200': (r) => r.status === 200 || r.status === 204,
  })

  let templatesData = JSON.parse(res.body)["data"]

  if (!checkOK || templatesData === undefined) {
    fail("Status check failed or did not receive list of ClusterRoleTemplateBindings data")
  }

  return res
}

export function listPRTBs(baseUrl, cookies) {
  let res = http.get(`${baseUrl}/v1/management.cattle.io.projectroletemplatebindings`, { cookies: cookies, tags: { name: "GET v1/management.cattle.io.projectroletemplatebindings" } })

  let checkOK = check(res, {
    '/v1/management.cattle.io.projectroletemplatebindings returns status 200': (r) => r.status === 200 || r.status === 204,
  })

  let templatesData = JSON.parse(res.body)["data"]

  if (!checkOK || templatesData === undefined) {
    fail("Status check failed or did not receive list of ProjectRoleTemplateBindings data")
  }

  return res
}

export function getGlobalRoles(baseUrl, cookies) {
  let res = http.get(`${baseUrl}/v1/management.cattle.io.globalroles`, { cookies: cookies, tags: { name: "GET v1/management.cattle.io.globalroles" } })
  check(res, {
    '/v1/management.cattle.io.globalroles returns status 200': (r) => r.status === 200 || r.status === 204,
  })
  return res
}

// Create a new RoleTemplate for the given context
/*
  Example:
  baseUrl = "myUrl"
  cookies = "my cookies"
  template = {
      "name": "child-role1",
      "apiGroups": [
        "management.cattle.io",
        "rbac.authorization.k8s.io"
      ],
      "resources": [
        "projects",
        "clusterroles"
      ],
      "verbs": [
      ["get", "list"],
      ["get", "list", "create"]
      ],
      "locked": false,
      "clusterCreatorDefault": false,
      "projectCreatorDefault": false,
      "context": "cluster" || "global" || "project",
      "roleTemplateIds": ["inheritedRoleTemplateIds"]
  }
  const res = createRoleTemplate(baseUrl, cookies, template)
*/
const defaultRoleTemplate = {
  "type": "roleTemplate",
  "name": "defaultDartboardRoleTemplate",
  "description": "Dartboard",
  "rules": [
    {
      "apiGroups": [
        "management.cattle.io"
      ],
      "resourceNames": [],
      "resources": [
        "projects"
      ],
      "verbs": [
        "get",
        "list"
      ]
    }
  ],
  "locked": false,
  "clusterCreatorDefault": false,
  "projectCreatorDefault": false,
  "context": "cluster",
  "roleTemplateIds": []
}
const inheritedRoleTemplate = {
  "name": "defaultInheritedRoleTemplate",
  "description": "Dartboard",
  "locked": false,
  "clusterCreatorDefault": false,
  "projectCreatorDefault": false,
  "context": "cluster",
  "roleTemplateIds": ["cluster-member"]
}
export function createRoleTemplate(baseUrl, cookies, template) {
  const res = http.post(`${baseUrl}/v3/roletemplates`,
    JSON.stringify(template),
    {
      headers: {
        accept: 'application/json',
      },
      cookies: cookies,
      tags: { name: "POST v3/roletemplates" }
    }
  )
  check(res, {
    '/v3/roletemplate returns status 201': (r) => r.status === 201,
  })

  return res
}

export function createGlobalRoleBinding(baseUrl, params, userId, roles = ["user"]) {
  if (params) {
    params.tags = { name: "POST v3/globalrolebindings" }
  } else {
    params = { tags: { name: "POST v3/globalrolebindings" } }
  }
  const res = http.post(
    `${baseUrl}/v3/globalrolebindings`,
    JSON.stringify({
      "type": "globalRoleBinding",
      "globalRoleId": roles,
      "userId": userId
    }),
    params
  )

  check(res, {
    '/v3/globalrolebindings returns status 201': (r) => r.status === 201 || r.status === 204,
  })

  return res
}


export function createPRTB(baseUrl, cookies, description = "Dartboard", projectId, roleTemplateId, userId, recordCheck = true) {
  const res = http.post(
    `${baseUrl}/v3/projectroletemplatebindings`,
    JSON.stringify({
      "type": "projectroletemplatebinding",
      "labels": {
        "description": description
      },
      "roleTemplateId": roleTemplateId,
      "userPrincipalId": `local://${userId}`,
      "projectId": projectId.replace("/", ":")
    }),
    {
      headers: {
        accept: 'application/json',
        'content-type': 'application/json',
      },
      cookies: cookies,
      tags: { name: "POST v3/projectroletemplatebindings" }
    }
  )

  if (recordCheck) {
    checkPRTB(res)
  }

  return res
}

export function checkPRTB(res) {
  return check(res, {
    '/v3/projectroletemplatebindings returns status 201 or 404': (r) => r.status === 201 || r.status === 404,
  })
}

export function createCRTB(baseUrl, cookies, description = "Dartboard", clusterId, roleTemplateId, userId) {
  const res = http.post(`${baseUrl}/v3/clusterroletemplatebindings`,
    JSON.stringify({
      "type": "clusterroletemplatebinding",
      "labels": {
        "description": description
      },
      "clusterId": clusterId,
      "roleTemplateId": roleTemplateId,
      "userPrincipalId": `local://${userId}`
    }),
    {
      headers: {
        accept: 'application/json',
        'content-type': 'application/json',
      },
      cookies: cookies,
      tags: { name: "POST v3/clusterroletemplatebindings" }
    }
  )

  check(res, {
    'POST v3/clusterroletemplatebindings returns status 201': (r) => r.status === 201,
  })

  return res
}

export function deleteUsersByPrefix(baseUrl, cookies, prefix = "Dartboard ") {
  let deletedAll = true

  let {res: res, usersData: usersData} = listUsers(baseUrl, cookies)
  if (res.status !== 200) {
    console.log("list users status: ", res.status)
    return false
  }

  usersData.filter(r => ("description" in r) && r["description"].startsWith(prefix)).forEach(r => {
    res = http.del(`${baseUrl}/v3/users/${r["id"]}`, null, { cookies: cookies, tags: { name: "DELETE v3/users" } })

    if (res.status !== 200 && res.status !== 204) {
      console.log("delete user status: ", res.status)
      deletedAll = false
    }

    check(res, {
      'DELETE /v3/users returns status 200': (r) => r.status === 200 || r.status === 204,
    })
  })

  return deletedAll
}

export function deleteGlobalRolesByPrefix(baseUrl, cookies, prefix = "Dartboard ") {
  let deletedAll = true

  let res = getGlobalRoles(baseUrl, cookies)
  if (res.status !== 200) {
    return false
  }

  JSON.parse(res.body)["data"].filter(r => ("description" in r) && r["description"].startsWith(prefix)).forEach(r => {
    res = http.del(`${baseUrl}/v3/globalRoles/${r["id"]}`, null, { cookies: cookies, tags: { name: "DELETE v3/globalRoles" } })

    if (res.status !== 200) {
      deletedAll = false
    }

    check(res, {
      'DELETE /v3/globalRoles returns status 200': (r) => r.status === 200 || r.status === 204,
    })
  })

  return deletedAll
}

export function deleteRoleTemplatesByPrefix(baseUrl, cookies, prefix = "Dartboard ") {
  let deletedAll = true

  let res = listRoleTemplates(baseUrl, cookies)
  if (res.status !== 200) {
    console.log("list roletemplates status: ", res.status)
    return false
  }

  JSON.parse(res.body)["data"].filter(r => ("description" in r) && r["description"].startsWith(prefix)).forEach(r => {
    res = http.del(`${baseUrl}/v3/roletemplates/${r["id"].replace("/", ":")}`, null, { cookies: cookies, tags: { name: "DELETE v3/roletemplates" } })


    if (res.status !== 200) {
      console.log("delete roletemplates status: ", res.status)
      deletedAll = false
    }

    check(res, {
      'DELETE /v3/roletemplates returns status 200': (r) => r.status === 200,
    })
  })

  return deletedAll
}

export function deleteCRTBsByDescriptionLabel(baseUrl, cookies, label = "Dartboard") {
  let deletedAll = true

  let res = listCRTBs(baseUrl, cookies)
  if (res.status !== 200) {
    console.log("list clusterroletemplatebindings status: ", res.status)
    return false
  }

  JSON.parse(res.body)["data"].filter(r => ("labels" in r) && ("description" in r["labels"]) && r["labels"].description == label).forEach(r => {
    res = http.del(`${baseUrl}/v3/clusterroletemplatebindings/${r["id"]}`, null, { cookies: cookies, tags: { name: "DELETE v3/clusterroletemplatebindings" } })


    if (res.status !== 200) {
      console.log("delete clusterroletemplatebindings status: ", res.status)
      deletedAll = false
    }

    check(res, {
      'DELETE /v3/clusterroletemplatebindings returns status 200': (r) => r.status === 200,
    })
  })

  return deletedAll
}

export function deletePRTBsByDescriptionLabel(baseUrl, cookies, label = "Dartboard") {
  let deletedAll = true

  let res = listPRTBs(baseUrl, cookies)
  if (res.status !== 200) {
    console.log("list projectroletemplatebindings status: ", res.status)
    return false
  }

  JSON.parse(res.body)["data"].filter(r => ("labels" in r) && ("description" in r["labels"]) && r["labels"].description == label).forEach(r => {
    res = http.del(`${baseUrl}/v3/projectroletemplatebindings/${r["id"]}`, null, { cookies: cookies, tags: { name: "DELETE v3/projectroletemplatebindings" } })


    if (res.status !== 200) {
      console.log("delete projectroletemplatebindings status: ", res.status)
      deletedAll = false
    }

    check(res, {
      'DELETE /v3/projectroletemplatebindings returns status 200': (r) => r.status === 200,
    })
  })

  return deletedAll
}
