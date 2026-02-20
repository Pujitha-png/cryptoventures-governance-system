import { ethers, network } from "hardhat";

async function moveTime(seconds: number) {
  await network.provider.send("evm_increaseTime", [seconds]);
  await network.provider.send("evm_mine");
}

async function main() {
  const [admin, m1, m2, m3, m4, m5, recipient] = await ethers.getSigners();
  const DAY = 24 * 60 * 60;

  const Governance = await ethers.getContractFactory("DAOGovernance");
  const gov = await Governance.deploy(
    15,
    3600,
    1_000_000_000,
    DAY,
    ethers.parseEther("2")
  );
  await gov.waitForDeployment();

  const members = [admin, m1, m2, m3, m4, m5];
  const stakes = ["300", "200", "180", "120", "100", "100"];

  for (let i = 0; i < members.length; i++) {
    await gov.connect(members[i]).deposit({ value: ethers.parseEther(stakes[i]) });
  }

  const p1Tx = await gov
    .connect(admin)
    .propose(0, recipient.address, ethers.parseEther("12"), "High conviction seed");
  await p1Tx.wait();
  const p1 = Number(await gov.proposalCount());

  const p2Tx = await gov
    .connect(m1)
    .propose(2, recipient.address, ethers.parseEther("1"), "Operational tooling");
  await p2Tx.wait();
  const p2 = Number(await gov.proposalCount());

  await moveTime(20);

  await gov.connect(admin).castVote(p1, 1);
  await gov.connect(m1).castVote(p1, 1);
  await gov.connect(m2).castVote(p1, 0);

  await gov.connect(m3).delegate(m4.address);
  await gov.connect(m4).castVote(p2, 1);

  await moveTime(3700);

  await gov.queue(p2);
  await moveTime(12 * 3600 + 5);
  await gov.execute(p2);

  console.log("Seeded governance address:", await gov.getAddress());
  console.log("Sample active/finished proposal IDs:", p1, p2);
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});