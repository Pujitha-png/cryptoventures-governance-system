import { ethers } from "hardhat";

async function main() {
  const [deployer] = await ethers.getSigners();
  console.log("Deploying with:", deployer.address);
  const DAY = 24 * 60 * 60;

  const Governance = await ethers.getContractFactory("DAOGovernance");
  const governance = await Governance.deploy(
    60,
    3600,
    1_000_000_000,
    2 * DAY,
    ethers.parseEther("2")
  );

  await governance.waitForDeployment();
  const governanceAddress = await governance.getAddress();
  console.log("DAOGovernance:", governanceAddress);
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});